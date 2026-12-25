# frozen_string_literal: true

module SolidOps
  module JobExtension
    extend ActiveSupport::Concern

    SERIALIZATION_KEY = "solid_ops_meta"
    CURRENT_KEY = "solid_ops_current"

    included do
      around_perform do |job, block|
        meta = @solid_ops_meta

        if meta
          SolidOps::Context.with(
            correlation_id: meta["correlation_id"],
            request_id: meta["request_id"],
            tenant_id: meta["tenant_id"],
            actor_id: meta["actor_id"]
          ) do
            job.send(:with_carried_current, &block)
          end
        else
          block.call
        end
      rescue StandardError => e
        SolidOps::JobExtension.record_failure(job, e)
        raise
      end
    end

    def self.record_failure(job, error)
      return unless SolidOps.configuration.enabled

      SolidOps.recorder.push("SolidOps::JobFailure", [SolidOps::JobFailure.attributes_from(job, error)])
    end

    # Inject current context into the serialized job payload (called during enqueue)
    def serialize
      # A retry is enqueued after the context was reset, so it passes on what it got.
      current = @solid_ops_current || JobExtension.serialize_current
      data = super.merge(SERIALIZATION_KEY => @solid_ops_meta || JobExtension.serialize_context)

      current.empty? ? data : data.merge(CURRENT_KEY => current)
    end

    # Restore context from the serialized job payload (called before perform)
    def deserialize(job_data)
      super
      @solid_ops_meta = job_data[SERIALIZATION_KEY] if job_data.key?(SERIALIZATION_KEY)
      @solid_ops_current = job_data.fetch(CURRENT_KEY, {})
    end

    def self.serialize_context
      SolidOps::Context.ensure_correlation_id!

      SolidOps::Current.attributes.slice(:correlation_id, :request_id, :tenant_id, :actor_id).stringify_keys
    end

    # Goes through Active Job's own serializer, so records travel as references.
    def self.serialize_current
      Array(SolidOps.configuration.current_attributes).to_h do |name|
        [name.to_s, ActiveJob::Arguments.serialize([name.to_s.constantize.attributes.compact])]
      end
    end

    private

    # Nested, so that each class is reset to what it held before the job.
    def with_carried_current(&block)
      @solid_ops_current.to_h.reduce(block) do |inner, (name, data)|
        -> { name.constantize.set(ActiveJob::Arguments.deserialize(data).first) { inner.call } }
      end.call
    end
  end
end
