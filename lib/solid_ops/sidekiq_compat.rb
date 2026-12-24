# frozen_string_literal: true

module SolidOps
  # The common Sidekiq::Job class methods on top of Active Job, so call sites can
  # stay as they are while job classes move over.
  #
  #   class ReportJob < ApplicationJob
  #     include SolidOps::SidekiqCompat
  #     sidekiq_options queue: "reports", retry: 5
  #   end
  module SidekiqCompat
    extend ActiveSupport::Concern

    # Sidekiq's own meaning of `retry: true`.
    DEFAULT_RETRIES = 25

    # Sidekiq treats larger numbers as timestamps and smaller ones as intervals.
    TIMESTAMP_THRESHOLD = 1_000_000_000

    # Seconds to wait before a retry, following Sidekiq's documented backoff.
    RETRY_WAIT = lambda do |executions|
      count = executions - 1
      (count**4) + 15 + (rand(10) * (count + 1))
    end

    class_methods do
      def perform_async(*args)
        enqueued_id(perform_later(*args))
      end

      def perform_in(interval, *args)
        seconds = interval.to_f
        time = seconds < TIMESTAMP_THRESHOLD ? Time.current + seconds : Time.zone.at(seconds)
        enqueued_id(set(wait_until: time).perform_later(*args))
      end
      alias_method :perform_at, :perform_in

      def perform_inline(*)
        perform_now(*)
      end

      # Takes an array of argument arrays, like Sidekiq.
      def perform_bulk(items, batch_size: 1_000)
        items.each_slice(batch_size).flat_map do |slice|
          jobs = slice.map { |args| new(*args) }
          ActiveJob.perform_all_later(jobs)
          jobs.map { |job| enqueued_id(job) }
        end
      end

      def sidekiq_options(options = {})
        options = options.symbolize_keys
        unsupported = options.keys - %i[queue retry]
        if unsupported.any?
          raise ArgumentError, "SolidOps::SidekiqCompat does not support sidekiq_options #{unsupported.join(", ")}. " \
                               "Run `bin/rails solid_ops:sidekiq_scan` for the replacement of each option."
        end

        queue_as(options[:queue]) if options[:queue]
        apply_sidekiq_retry(options[:retry]) if options.key?(:retry)
      end

      private

      def enqueued_id(job)
        job.job_id if job.respond_to?(:successfully_enqueued?) && job.successfully_enqueued?
      end

      def apply_sidekiq_retry(value)
        return if [false, nil, 0].include?(value)

        retries = value == true ? DEFAULT_RETRIES : Integer(value)
        retry_on(StandardError, attempts: retries + 1, wait: RETRY_WAIT)
      end
    end

    def jid
      job_id
    end
  end
end
