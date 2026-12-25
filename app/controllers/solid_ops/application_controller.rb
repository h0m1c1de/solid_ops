# frozen_string_literal: true

module SolidOps
  class ApplicationController < ActionController::Base
    layout "solid_ops/application"
    helper SolidOps::ApplicationHelper, SolidOps::ActionsHelper, SolidOps::ChartsHelper, SolidOps::NavigationHelper, SolidOps::JobsHelper, SolidOps::CacheHelper
    helper_method :solid_queue_available?, :solid_cache_available?, :solid_cable_available?,
                  :component_diagnostics, :batches_available?, :dynamic_tasks_available?, :failed_count

    # Everything needed to name a job's state without a query per row.
    JOB_EXECUTIONS = %i[ready_execution claimed_execution failed_execution scheduled_execution blocked_execution].freeze

    protect_from_forgery with: :exception

    before_action :authenticate_solid_ops!
    before_action :authorize_change!, unless: -> { request.get? || request.head? }

    # Counting stops here, so list pages stay fast on tables with millions of rows.
    COUNT_CAP = 10_000

    # Sent by the script when it asks only for the parts of a page that are live.
    LIVE_HEADER = "X-SolidOps-Live"

    private

    def authenticate_solid_ops!
      check = SolidOps.configuration.auth_check
      allowed = check.respond_to?(:call) ? check.call(self) : SolidOps.configuration.open_access?
      return if performed? || allowed

      render plain: "Unauthorized. Set auth_check in config/initializers/solid_ops.rb to open this dashboard.", status: :unauthorized
    end

    def authorize_change!
      action = Extensions::Action.new(controller: controller_path, name: action_name, params: params.to_unsafe_h)
      return if SolidOps.extensions.permitted?(self, action) && SolidOps.extensions.authorized?(self)

      render plain: "You are not allowed to make this change.", status: :forbidden
    end

    def live_request?
      request.headers[LIVE_HEADER].present?
    end

    # Shown in the navigation of every page.
    def failed_count
      return 0 unless solid_queue_available?

      @failed_count ||= capped_count(SolidQueue::FailedExecution)
    end

    def capped_count(scope)
      scope.limit(COUNT_CAP + 1).count
    end

    # Server-side pagination helper — returns the records of the page, loaded, so
    # that a view asking any? does not run the query again,
    # and sets @current_page, @total_pages, @total_count, @per_page
    def paginate(scope, per_page: 25)
      @per_page     = per_page
      # With several columns selected, Rails counts only rows where the last is set.
      @total_count  = scope.unscope(:select).limit(COUNT_CAP + 1).count
      @count_capped = @total_count > COUNT_CAP
      @total_count  = COUNT_CAP if @count_capped
      @total_pages  = [(@total_count.to_f / @per_page).ceil, 1].max
      @current_page = params[:page].to_i.clamp(1, @total_pages)
      return scope.none if @total_count.zero?

      scope.offset((@current_page - 1) * @per_page).limit(@per_page).load
    end

    def solid_queue_available?
      return false unless defined?(SolidQueue)

      @@_sq_available = SolidQueue::Job.table_exists? unless defined?(@@_sq_available)
      @@_sq_available
    rescue StandardError
      false
    end

    def solid_cache_available?
      return false unless defined?(SolidCache)

      @@_sc_available = SolidCache::Entry.table_exists? unless defined?(@@_sc_available)
      @@_sc_available
    rescue StandardError
      false
    end

    def solid_cable_available?
      return false unless defined?(SolidCable)

      @@_scb_available = SolidCable::Message.table_exists? unless defined?(@@_scb_available)
      @@_scb_available
    rescue StandardError
      false
    end

    # Batches arrived in Solid Queue 1.7 behind an optional migration.
    def batches_available?
      solid_queue_available? && defined?(SolidQueue::Batch) && SolidQueue::Batch.migrated?
    end

    def dynamic_tasks_available?
      SolidQueue.respond_to?(:schedule_recurring_task)
    end

    # False when the gem was upgraded but its new migration has not run yet.
    def job_tables_available?
      SolidOps::JobStatus.table_exists?
    end

    def require_solid_queue!
      return if solid_queue_available?

      render_component_unavailable(
        name: "Solid Queue",
        gem: "solid_queue",
        install_command: "bin/rails solid_queue:install",
        description: "background job processing"
      )
    end

    def require_solid_cache!
      return if solid_cache_available?

      render_component_unavailable(
        name: "Solid Cache",
        gem: "solid_cache",
        install_command: "bin/rails solid_cache:install",
        description: "database-backed caching"
      )
    end

    def require_solid_cable!
      return if solid_cable_available?

      render_component_unavailable(
        name: "Solid Cable",
        gem: "solid_cable",
        install_command: "bin/rails solid_cable:install",
        description: "database-backed Action Cable"
      )
    end

    def render_component_unavailable(name:, gem:, install_command:, description:)
      @component_name = name
      @component_gem = gem
      @install_command = install_command
      @component_description = description
      render "solid_ops/shared/component_unavailable", status: :service_unavailable
    end

    def component_diagnostics
      @component_diagnostics ||= {
        queue: check_component("SolidQueue", "SolidQueue::Job"),
        cache: check_component("SolidCache", "SolidCache::Entry"),
        cable: check_component("SolidCable", "SolidCable::Message")
      }
    end

    def check_component(mod_name, model_name)
      unless Object.const_defined?(mod_name)
        return { available: false, reason: "Gem not loaded — #{mod_name.underscore} is not in Gemfile or not required" }
      end

      model = model_name.constantize
      return { available: false, reason: "No database connection for #{model_name}" } unless model.connection

      db_config = model.connection_db_config
      db_info = "#{db_config.adapter}://#{db_config.database}"

      return { available: false, reason: "Table '#{model.table_name}' not found in #{db_info} — run db:migrate" } unless model.table_exists?

      { available: true, reason: "Connected to #{db_info}, table '#{model.table_name}' exists" }
    rescue StandardError => e
      { available: false, reason: "#{e.class}: #{e.message}" }
    end
  end
end
