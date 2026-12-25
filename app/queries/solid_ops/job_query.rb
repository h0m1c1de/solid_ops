# frozen_string_literal: true

module SolidOps
  # Filters Solid Queue jobs by state, queue, class, error, age and free text.
  class JobQuery
    STATES = %w[ready scheduled claimed blocked failed finished].freeze
    PERIODS = { "1h" => 1.hour, "24h" => 24.hours, "7d" => 7.days }.freeze
    FILTERS = %i[state queue job_class error period q].freeze
    UUID = /\A\h{8}(-\h{4}){3}-\h{12}\z/

    attr_reader :filters

    def initialize(params)
      params = params.to_unsafe_h if params.respond_to?(:to_unsafe_h)
      @filters = params.symbolize_keys.slice(*FILTERS).transform_values(&:to_s).compact_blank
      @filters.delete(:state) unless STATES.include?(state)
    end

    def state
      filters[:state]
    end

    def scope
      scope = by_state(SolidQueue::Job.all)
      scope = scope.where(queue_name: filters[:queue]) if filters[:queue]
      scope = scope.where(class_name: filters[:job_class]) if filters[:job_class]
      scope = scope.where(created_at: PERIODS[filters[:period]].ago..) if PERIODS.key?(filters[:period])
      scope = by_error(scope) if filters[:error]
      scope = by_text(scope) if filters[:q]
      scope
    end

    private

    def by_state(scope)
      case state
      when nil then scope
      when "finished" then scope.where.not(finished_at: nil)
      else scope.where(id: SolidQueue.const_get(:"#{state.capitalize}Execution").select(:job_id))
      end
    end

    # error is a JSON document in a text column, so the class is matched as text.
    def by_error(scope)
      pattern = "%\"exception_class\":#{like(filters[:error].to_json)}%"
      scope.where(id: SolidQueue::FailedExecution.where("error LIKE ? ESCAPE '!'", pattern).select(:job_id))
    end

    def by_text(scope)
      # A job id has an index; free text has to read every job.
      job_id = filters[:q].strip
      return scope.where(active_job_id: job_id) if UUID.match?(job_id) && SolidQueue::Job.exists?(active_job_id: job_id)

      pattern = "%#{like(filters[:q])}%"
      scope.where("class_name LIKE :p ESCAPE '!' OR active_job_id LIKE :p ESCAPE '!' OR arguments LIKE :p ESCAPE '!'", p: pattern)
    end

    def like(text)
      SolidQueue::Job.sanitize_sql_like(text, "!")
    end
  end
end
