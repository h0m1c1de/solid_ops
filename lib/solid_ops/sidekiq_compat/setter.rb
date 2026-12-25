# frozen_string_literal: true

module SolidOps
  module SidekiqCompat
    # What `set` returns: the enqueue methods of Sidekiq, with options for this call only.
    class Setter < ActiveJob::ConfiguredJob
      SUPPORTED_OPTIONS = %i[queue wait wait_until priority].freeze

      def initialize(job_class, options = {})
        options = options.to_h.symbolize_keys
        SidekiqCompat.reject_unsupported!("set", options.keys - SUPPORTED_OPTIONS)
        super
      end

      def set(options)
        self.class.new(@job_class, @options.merge(options.to_h.symbolize_keys))
      end

      def perform_async(*args)
        SidekiqCompat.enqueued_id(perform_later(*SidekiqCompat.stringify(args)))
      end

      def perform_in(interval, *)
        set(wait_until: SidekiqCompat.time_from(interval)).perform_async(*)
      end
      alias perform_at perform_in

      # Raises the error of a failed job instead of retrying it, like Sidekiq.
      def perform_inline(*args)
        job = @job_class.new(*SidekiqCompat.stringify(args)).set(@options)
        job.sidekiq_inline = true
        job.perform_now
      end
      alias perform_sync perform_inline

      # Takes an array of argument arrays, like Sidekiq.
      def perform_bulk(items, batch_size: 1_000)
        items.each_slice(batch_size).flat_map do |slice|
          jobs = slice.map { |args| @job_class.new(*SidekiqCompat.stringify(args)).set(@options) }
          ActiveJob.perform_all_later(jobs)
          jobs.map { |job| SidekiqCompat.enqueued_id(job) }
        end
      end
    end
  end
end
