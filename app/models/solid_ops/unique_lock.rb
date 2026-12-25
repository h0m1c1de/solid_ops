# frozen_string_literal: true

module SolidOps
  # Row lock behind SolidOps::Unique. The unique index on digest is the guard;
  # expires_at frees the key when a job is deleted without ever running.
  class UniqueLock < ActiveRecord::Base
    self.table_name = "solid_ops_unique_locks"

    class << self
      def acquire?(digest:, job:, expires_at:)
        where(digest: digest).where("expires_at <= ?", Time.current).delete_all

        # Skips duplicates in SQL. Rescuing RecordNotUnique would abort a
        # surrounding PostgreSQL transaction.
        insert({ digest: digest, active_job_id: job.job_id, job_class: job.class.name, expires_at: expires_at, created_at: Time.current })

        exists?(digest: digest, active_job_id: job.job_id)
      end

      def release(digest:, job:)
        where(digest: digest, active_job_id: job.job_id).delete_all
      end

      def purge_expired!
        BatchDelete.call(where("expires_at <= ?", Time.current))
      end
    end
  end
end
