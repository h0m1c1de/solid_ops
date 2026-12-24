# frozen_string_literal: true

require "digest"

module SolidOps
  # Keeps at most one pending job per key. The key is free again as soon as the
  # job starts, so work that arrives while it runs is never lost.
  #
  #   class SyncAccountJob < ApplicationJob
  #     include SolidOps::Unique
  #     unique_for 30.minutes, key: ->(account, **) { account.id }
  #   end
  #
  # A duplicate perform_later returns false. perform_all_later skips Active Job
  # callbacks, so it skips this check too.
  module Unique
    extend ActiveSupport::Concern

    included do
      class_attribute :solid_ops_unique_ttl, instance_accessor: false, default: 1.hour
      class_attribute :solid_ops_unique_key, instance_accessor: false

      around_enqueue :enqueue_unless_pending
      before_perform { |job| SolidOps::UniqueLock.release(digest: job.solid_ops_unique_digest, job: job) }
    end

    class_methods do
      # ttl must be longer than the job can wait in the queue, delay included.
      def unique_for(ttl, key: nil)
        self.solid_ops_unique_ttl = ttl
        self.solid_ops_unique_key = key
      end
    end

    def solid_ops_unique_digest
      key = self.class.solid_ops_unique_key
      parts = key ? [key.call(*arguments)] : arguments

      Digest::SHA256.hexdigest([self.class.name, ActiveJob::Arguments.serialize(parts)].to_json)
    end

    private

    def enqueue_unless_pending
      digest = solid_ops_unique_digest
      starts_at = scheduled_at ? Time.zone.at(scheduled_at.to_f) : Time.current
      expires_at = [starts_at, Time.current].max + self.class.solid_ops_unique_ttl

      # Returning without yielding stops the enqueue.
      return unless SolidOps::UniqueLock.acquire?(digest: digest, job: self, expires_at: expires_at)

      begin
        yield
      ensure
        # Covers an error, an abort by a later callback and a refusal by the adapter.
        SolidOps::UniqueLock.release(digest: digest, job: self) unless successfully_enqueued?
      end
    end
  end
end
