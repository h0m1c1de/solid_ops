# frozen_string_literal: true

module SolidOps
  # One failed attempt of a job. Unlike SolidQueue::FailedExecution, a row stays
  # after the job is retried, so attempts that later succeeded remain visible.
  class JobFailure < ActiveRecord::Base
    self.table_name = "solid_ops_job_failures"

    BACKTRACE_LINES = 30
    MESSAGE_BYTES = 10_000

    scope :recent, -> { order(failed_at: :desc, id: :desc) }
    scope :for_job, ->(active_job_id) { where(active_job_id: active_job_id) }

    def self.attributes_from(job, error)
      {
        active_job_id: job.job_id,
        job_class: job.class.name.to_s,
        queue_name: job.queue_name,
        attempt: job.executions,
        exception_class: error.class.name.to_s,
        message: error.message.to_s.scrub.delete("\u0000").truncate_bytes(MESSAGE_BYTES),
        backtrace: Array(error.backtrace).first(BACKTRACE_LINES).join("\n"),
        failed_at: Time.current
      }
    end

    def self.purge!(before:)
      BatchDelete.call(where("failed_at < ?", before))
    end
  end
end
