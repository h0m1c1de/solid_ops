# frozen_string_literal: true

module SolidOps
  class Engine < ::Rails::Engine
    isolate_namespace SolidOps

    # Load rake tasks
    rake_tasks do
      load File.expand_path("../tasks/solid_ops.rake", __dir__)
    end

    # Insert middleware early to assign correlation + request context
    initializer "solid_ops.middleware" do |app|
      app.middleware.insert_before(0, SolidOps::Middleware)
    end

    # Hook into ActiveJob once it's loaded
    initializer "solid_ops.active_job" do
      ActiveSupport.on_load(:active_job) do
        include SolidOps::JobExtension
      end
    end

    # Install instrumentation subscribers after Rails boots
    initializer "solid_ops.subscribers" do
      ActiveSupport.on_load(:after_initialize) do
        SolidOps::Subscribers.install! if defined?(SolidOps::Subscribers)
      end
    end

    # Warn loudly if no auth_check is configured (the dashboard answers 401)
    initializer "solid_ops.auth_warning" do
      config.after_initialize do
        unless SolidOps.configuration.auth_check.respond_to?(:call) || SolidOps.configuration.open_access?
          Rails.logger.warn(
            "[SolidOps] WARNING: No auth_check configured, so the dashboard answers 401. " \
            "Set SolidOps.configure { |c| c.auth_check = ->(controller) { controller.current_user&.admin? } } " \
            "in an initializer, or c.allow_unauthenticated = true if your routes already protect it."
          )
        end
      end
    end
  end
end
