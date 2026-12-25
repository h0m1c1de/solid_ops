# frozen_string_literal: true

require_relative "sidekiq_compat/retries"

module SolidOps
  # The common Sidekiq::Job class methods on top of Active Job, so call sites can
  # stay as they are while job classes move over.
  #
  #   class ReportJob < ApplicationJob
  #     include SolidOps::SidekiqCompat
  #     sidekiq_options queue: "reports", retry: 5
  #   end
  #
  # As in Sidekiq, a job without a retry option is retried 25 times.
  module SidekiqCompat
    extend ActiveSupport::Concern

    # Sidekiq treats larger numbers as timestamps and smaller ones as intervals.
    TIMESTAMP_THRESHOLD = 1_000_000_000

    # Solid Queue always keeps the backtrace of a failed job, so that option needs no code.
    SUPPORTED_OPTIONS = %i[queue retry dead backtrace].freeze

    # Loaded on first use, because it needs Active Job.
    autoload :Setter, "solid_ops/sidekiq_compat/setter"

    class << self
      def reject_unsupported!(method, options)
        return if options.empty?

        raise ArgumentError, "SolidOps::SidekiqCompat does not support #{method} #{options.join(", ")}. " \
                             "Run `bin/rails solid_ops:sidekiq_scan` for the replacement of each option."
      end

      def enqueued_id(job)
        job.job_id if job.respond_to?(:successfully_enqueued?) && job.successfully_enqueued?
      end

      def time_from(interval)
        seconds = interval.to_f
        seconds < TIMESTAMP_THRESHOLD ? Time.current + seconds : Time.zone.at(seconds)
      end

      # nil means that the job is never retried and never "exhausted".
      def retry_limit(value)
        case value
        when true then Retries::DEFAULT_RETRIES
        when false, nil then nil
        else Integer(value)
        end
      end

      # Sidekiq sends arguments through JSON, so a job reads options["id"] even
      # when the caller wrote id: 1. Active Job would hand over the symbol.
      def stringify(value)
        case value
        when Symbol then value.to_s
        when Array then value.map { |item| stringify(item) }
        when Hash then value.to_h { |key, item| [key.is_a?(Symbol) ? key.to_s : key, stringify(item)] }
        else value
        end
      end
    end

    include Retries

    class_methods do
      delegate :perform_async, :perform_in, :perform_at, :perform_inline, :perform_sync, :perform_bulk, to: :set

      def set(options = {})
        Setter.new(self, options)
      end

      def sidekiq_options(options = {})
        options = options.to_h.symbolize_keys
        SidekiqCompat.reject_unsupported!("sidekiq_options", options.keys - SUPPORTED_OPTIONS)

        queue_as(options[:queue]) if options[:queue]
        self.sidekiq_dead = options[:dead] != false if options.key?(:dead)
        self.sidekiq_retries = SidekiqCompat.retry_limit(options[:retry]) if options.key?(:retry)
      end
    end

    # Set by a Sidekiq process that still runs the jobs left in Redis. It calls
    # perform on the job directly, so class names and arguments keep working.
    attr_writer :jid
    attr_accessor :_context

    def jid
      @jid || job_id
    end
  end
end
