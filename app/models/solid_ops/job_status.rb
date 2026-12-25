# frozen_string_literal: true

module SolidOps
  # Live state of a job that includes SolidOps::Trackable.
  class JobStatus < ActiveRecord::Base
    self.table_name = "solid_ops_job_statuses"

    STATES = %w[queued working completed failed].freeze

    validates :state, inclusion: { in: STATES }

    STATES.each { |name| define_method(:"#{name}?") { state == name } }

    def self.track(job, **changes)
      status = find_or_create_by!(active_job_id: job.job_id) do |record|
        record.job_class = job.class.name
        record.state = "queued"
      end
      status.update!(changes)
      status
    end

    def self.purge!(before:)
      BatchDelete.call(where("updated_at < ?", before))
    end

    # Whole number from 0 to 100, or nil when the job never reported a total.
    def percent
      return 100 if completed?
      return unless total&.positive?

      (progress * 100 / total).clamp(0, 100)
    end
  end
end
