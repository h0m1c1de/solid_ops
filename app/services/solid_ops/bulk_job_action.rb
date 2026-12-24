# frozen_string_literal: true

module SolidOps
  # Retries or discards every job in a scope. Running and finished jobs are
  # skipped: Solid Queue cannot discard a job in progress.
  class BulkJobAction
    OPERATIONS = %w[retry discard].freeze
    DISCARDABLE = %w[Ready Scheduled Blocked Failed].freeze

    # Bounds one request. The notice tells the operator when more remain.
    LIMIT = 10_000
    BATCH_SIZE = 500

    def initialize(scope, operation)
      raise ArgumentError, "Unknown operation #{operation.inspect}" unless OPERATIONS.include?(operation)

      @scope = scope
      @operation = operation
    end

    # Number of jobs changed.
    def call
      ids = @scope.limit(LIMIT).pluck(:id)
      ids.each_slice(BATCH_SIZE).sum do |slice|
        jobs = SolidQueue::Job.where(id: slice).to_a
        @operation == "retry" ? retry_jobs(jobs) : discard_jobs(jobs)
      end
    end

    private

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
