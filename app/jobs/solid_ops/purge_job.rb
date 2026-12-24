# frozen_string_literal: true

module SolidOps
  class PurgeJob < ActiveJob::Base
    queue_as :default

    def perform
      retention = SolidOps.configuration.retention_period
      return unless retention

      cutoff = retention.ago
      deleted = SolidOps::Event.purge!(before: cutoff)
      deleted += SolidOps::JobFailure.purge!(before: cutoff)
      deleted += SolidOps::JobStatus.purge!(before: cutoff)
      deleted += SolidOps::UniqueLock.purge_expired!
      Rails.logger.info { "[SolidOps] Purged #{deleted} rows older than #{cutoff}" }
    end
  end
end
