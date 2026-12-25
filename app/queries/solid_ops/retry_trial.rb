# frozen_string_literal: true

module SolidOps
  # The outcome of the one job that was retried before the rest of its group.
  # A job that raises again but has attempts left is a new row in Solid Queue
  # with the same Active Job id, so the newest row is the one that counts.
  class RetryTrial
    attr_reader :id, :job

    def self.find(job_id)
      new(SolidQueue::Job.find_by(id: job_id), job_id.to_i)
    end

    def initialize(first, job_id)
      @id = job_id
      @job = first && SolidQueue::Job.where(active_job_id: first.active_job_id).order(id: :desc).first
    end

    # running, finished, retrying or failed. A row that is gone has finished in an
    # application that does not keep finished jobs.
    def outcome
      return "finished" if job.nil? || job.finished?
      return "failed" if job.failed?

      job.id == id ? "running" : "retrying"
    end

    def finished?
      outcome == "finished"
    end
  end
end
