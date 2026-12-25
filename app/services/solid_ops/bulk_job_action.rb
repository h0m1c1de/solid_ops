# frozen_string_literal: true

module SolidOps
  # Retries or discards every job in a scope. Running and finished jobs are
  # skipped: Solid Queue cannot discard a job in progress.
  class BulkJobAction
    OPERATIONS = %w[retry discard].freeze
    DISCARDABLE = %w[Ready Scheduled Blocked Failed].freeze

    # Bound one request in jobs and in seconds. Solid Queue writes to every job
    # that it retries, so ten thousand can outlast the timeout of a web server.
    LIMIT = 10_000
    TIME_LIMIT = 10
    BATCH_SIZE = 500

    def initialize(scope, operation)
      raise ArgumentError, "Unknown operation #{operation.inspect}" unless OPERATIONS.include?(operation)

      @scope = scope
      @operation = operation
    end

    # Number of jobs changed.
    def call
      deadline = now + TIME_LIMIT
      ids = @scope.limit(LIMIT + 1).pluck(:id)
      batches = ids.first(LIMIT).each_slice(BATCH_SIZE).to_a

      changed = 0
      changed += change(batches.shift) until batches.empty? || now >= deadline
      @stopped_early = batches.any? || ids.size > LIMIT
      changed
    end

    # True when call reached a bound before the end of the scope.
    def stopped_early?
      @stopped_early || false
    end

    private

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def change(ids)
      jobs = SolidQueue::Job.where(id: ids).to_a
      @operation == "retry" ? retry_jobs(jobs) : discard_jobs(jobs)
    end

    def retry_jobs(jobs)
      count_removed(SolidQueue::FailedExecution, jobs) { SolidQueue::FailedExecution.retry_all(jobs) }
    end

    def discard_jobs(jobs)
      DISCARDABLE.sum do |state|
        execution_class = SolidQueue.const_get(:"#{state}Execution")
        count_removed(execution_class, jobs) { execution_class.discard_all_from_jobs(jobs) }
      end
    end

    def count_removed(execution_class, jobs)
      scope = execution_class.where(job_id: jobs.map(&:id))
      before = scope.count
      return 0 if before.zero?

      yield
      before - scope.count
    end
  end
end
