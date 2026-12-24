# frozen_string_literal: true

module SolidOps
  # Answers whether jobs are being worked: a live worker, a live dispatcher and,
  # when health_max_latency is set, no ready job that has waited too long.
  class HealthCheck
    def failures
      return ["solid_queue"] unless defined?(SolidQueue)

      @failures ||= [
        ("worker" unless alive?("Worker")),
        ("dispatcher" unless alive?("Dispatcher")),
        ("latency" if too_slow?)
      ].compact
    rescue ActiveRecord::ActiveRecordError
      @failures = ["database"]
    end

    def healthy?
      failures.empty?
    end

    # Seconds the oldest job in an unpaused queue has been ready.
    def latency
      oldest = SolidQueue::ReadyExecution.where.not(queue_name: SolidQueue::Pause.select(:queue_name)).minimum(:created_at)
      oldest ? (Time.current - oldest).to_f : 0.0
    end

    private

    def alive?(kind)
      SolidQueue::Process.where(kind: kind).exists?(last_heartbeat_at: SolidQueue.process_alive_threshold.ago..)
    end

    def too_slow?
      limit = SolidOps.configuration.health_max_latency
      limit.present? && latency > limit
    end
  end
end
