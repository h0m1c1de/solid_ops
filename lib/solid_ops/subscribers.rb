# frozen_string_literal: true

module SolidOps
  module Subscribers
    # MySQL string columns hold 255 characters; cache keys are often longer.
    MAX_NAME_LENGTH = 255
    BULK_INSERT_SIZE = 500

    class << self
      def install!
        return unless SolidOps.configuration.enabled
        return if @installed

        @installed = true
        subscribe_cable!
        subscribe_jobs!
        subscribe_cache!
      end

      private

      def subscribe_cable!
        ActiveSupport::Notifications.subscribe("broadcast.action_cable") do |*args|
          e = ActiveSupport::Notifications::Event.new(*args)
          p = e.payload || {}

          record_event!(
            event_type: "cable.broadcast",
            name: (p[:broadcasting] || p[:stream] || p[:channel] || "unknown").to_s,
            duration_ms: e.duration,
            metadata: {
              broadcasting: p[:broadcasting],
              message_bytes: bytesize(p[:message])
            }
          )
        end
      end

      def subscribe_jobs!
        # Immediate and delayed enqueues are separate Active Job notifications.
        %w[enqueue.active_job enqueue_at.active_job].each do |notification|
          ActiveSupport::Notifications.subscribe(notification) do |*args|
            e = ActiveSupport::Notifications::Event.new(*args)
            p = e.payload || {}

            record_event!(**enqueue_event(p[:job], adapter: p[:adapter], duration_ms: e.duration))
          end
        end

        # perform_all_later emits one notification for the whole set.
        ActiveSupport::Notifications.subscribe("enqueue_all.active_job") do |*args|
          e = ActiveSupport::Notifications::Event.new(*args)
          p = e.payload || {}
          enqueued = Array(p[:jobs]).select(&:successfully_enqueued?)

          record_events!(enqueued.map { |job| enqueue_event(job, adapter: p[:adapter], duration_ms: e.duration) })
        end

        ActiveSupport::Notifications.subscribe("perform_start.active_job") do |*args|
          e = ActiveSupport::Notifications::Event.new(*args)
          p = e.payload || {}
          job = p[:job]

          record_event!(
            event_type: "job.perform_start",
            name: job_name(job),
            duration_ms: e.duration,
            metadata: job_metadata(job)
          )
        end

        ActiveSupport::Notifications.subscribe("perform.active_job") do |*args|
          e = ActiveSupport::Notifications::Event.new(*args)
          p = e.payload || {}
          job = p[:job]

          record_event!(
            event_type: "job.perform",
            name: job_name(job),
            duration_ms: e.duration,
            metadata: job_metadata(job).merge(exception: p[:exception_object]&.class&.name)
          )
        end
      end

      def subscribe_cache!
        ActiveSupport::Notifications.subscribe("cache_read.active_support") do |*args|
          e = ActiveSupport::Notifications::Event.new(*args)
          p = e.payload || {}

          record_event!(
            event_type: "cache.read",
            name: p[:key].to_s,
            duration_ms: e.duration,
            metadata: {
              hit: p[:hit],
              store: p[:store].to_s
            }
          )
        end

        ActiveSupport::Notifications.subscribe("cache_write.active_support") do |*args|
          e = ActiveSupport::Notifications::Event.new(*args)
          p = e.payload || {}

          record_event!(
            event_type: "cache.write",
            name: p[:key].to_s,
            duration_ms: e.duration,
            metadata: {
              store: p[:store].to_s,
              value_bytes: bytesize(p[:value])
            }
          )
        end

        ActiveSupport::Notifications.subscribe("cache_delete.active_support") do |*args|
          e = ActiveSupport::Notifications::Event.new(*args)
          p = e.payload || {}

          record_event!(
            event_type: "cache.delete",
            name: p[:key].to_s,
            duration_ms: e.duration,
            metadata: {
              store: p[:store].to_s
            }
          )
        end
      end

      def enqueue_event(job, adapter:, duration_ms:)
        {
          event_type: "job.enqueue",
          name: job_name(job),
          duration_ms: duration_ms,
          metadata: job_metadata(job).merge(
            queue: job&.queue_name.to_s,
            adapter: adapter.to_s,
            scheduled_at: scheduled_at(job)
          )
        }
      end

      # Active Job 7.0 stored scheduled_at as a Float; later versions use a Time.
      def scheduled_at(job)
        time = job&.scheduled_at
        time && Time.at(time.to_f).utc.iso8601(3)
      end

      def record_event!(**event)
        return unless SolidOps.configuration.sample?

        recording { SolidOps::Event.create!(event_attributes(**event)) }
      end

      # Bulk insert, so perform_all_later never costs one query per job.
      def record_events!(events)
        sampled = events.select { SolidOps.configuration.sample? }
        return if sampled.empty?

        recording do
          sampled.each_slice(BULK_INSERT_SIZE) do |slice|
            SolidOps::Event.insert_all!(slice.map { |event| event_attributes(**event) })
          end
        end
      end

      # Guards against recursion (our own writes emit notifications) and makes
      # sure a recording failure never reaches the host application.
      def recording
        return if Thread.current[:solid_ops_recording]

        begin
          Thread.current[:solid_ops_recording] = true
          yield
        rescue StandardError => e
          Rails.logger.warn("[SolidOps] Failed to record event: #{e.class}: #{e.message}") if defined?(Rails.logger)
          nil
        ensure
          Thread.current[:solid_ops_recording] = false
        end
      end

      def event_attributes(event_type:, name:, duration_ms:, metadata:)
        SolidOps::Context.ensure_correlation_id!

        meta = metadata || {}
        meta = SolidOps.configuration.redactor.call(meta) if SolidOps.configuration.redactor
        meta = truncate_meta(meta)

        {
          event_type: event_type,
          name: name.to_s.truncate(MAX_NAME_LENGTH),
          correlation_id: SolidOps::Current.correlation_id,
          request_id: SolidOps::Current.request_id,
          tenant_id: SolidOps::Current.tenant_id,
          actor_id: SolidOps::Current.actor_id,
          duration_ms: duration_ms,
          occurred_at: Time.current,
          metadata: meta
        }
      end

      def truncate_meta(meta)
        max = SolidOps.configuration.max_payload_bytes.to_i
        safe = safe_serialize(meta)
        return safe if max <= 0

        json = safe.to_json
        return safe if json.bytesize <= max

        { truncated: true, max_bytes: max, bytes: json.bytesize }
      rescue StandardError
        { unserializable: true }
      end

      def job_name(job)
        return "unknown" unless job

        job.class.name.to_s
      end

      def job_metadata(job)
        return {} unless job

        {
          job_id: job.job_id,
          provider_job_id: job.provider_job_id,
          queue_name: job.queue_name,
          arguments: safe_arguments(job.arguments)
        }
      end

      def safe_arguments(args)
        max = SolidOps.configuration.max_payload_bytes.to_i
        json = Array(args).map { |a| safe_serialize(a) }.to_json
        return Array(args).map { |a| safe_serialize(a) } if max <= 0 || json.bytesize <= max

        { truncated: true, max_bytes: max }
      rescue StandardError
        { unserializable: true }
      end

      def safe_serialize(obj)
        case obj
        when String, Numeric, NilClass, TrueClass, FalseClass
          obj
        when Hash
          obj.transform_values { |v| safe_serialize(v) }
        when Array
          obj.map { |v| safe_serialize(v) }
        else
          obj.to_s
        end
      rescue StandardError
        obj.class.name.to_s
      end

      def bytesize(value)
        return nil if value.nil?

        s = value.is_a?(String) ? value : value.to_s
        s.bytesize
      rescue StandardError
        nil
      end
    end
  end
end
