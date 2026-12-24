# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::Subscribers do
  before do
    SolidOps.configure do |c|
      c.enabled = true
      c.sample_rate = 1.0
    end
    SolidOps::Current.correlation_id = "test-corr"
  end

  after { SolidOps::Current.reset }

  describe ".install!" do
    it "does nothing when disabled" do
      SolidOps.configure { |c| c.enabled = false }
      # Should not subscribe to anything
      expect { described_class.install! }.not_to raise_error
    end

    it "subscribes only once when called multiple times" do
      2.times { described_class.install! }

      expect { ActiveSupport::Notifications.instrument("broadcast.action_cable", broadcasting: "room") }
        .to change(SolidOps::Event, :count).by(1)
    end
  end

  describe "record_event!" do
    # Access the private method for direct testing
    def record_event!(**args)
      described_class.send(:record_event!, **args)
    end

    it "creates an Event record" do
      expect do
        record_event!(
          event_type: "test.event",
          name: "TestJob",
          duration_ms: 42.5,
          metadata: { foo: "bar" }
        )
      end.to change(SolidOps::Event, :count).by(1)

      event = SolidOps::Event.last
      expect(event.event_type).to eq("test.event")
      expect(event.name).to eq("TestJob")
      expect(event.duration_ms).to eq(42.5)
      expect(event.correlation_id).to eq("test-corr")
    end

    it "does not record when sampling returns false" do
      SolidOps.configure { |c| c.sample_rate = 0.0 }

      expect do
        record_event!(event_type: "test.skip", name: "x", duration_ms: 1, metadata: {})
      end.not_to change(SolidOps::Event, :count)
    end

    it "prevents recursive recording" do
      Thread.current[:solid_ops_recording] = true

      expect do
        record_event!(event_type: "test.recursive", name: "x", duration_ms: 1, metadata: {})
      end.not_to change(SolidOps::Event, :count)

      Thread.current[:solid_ops_recording] = false
    end

    it "applies redactor when configured" do
      SolidOps.configure { |c| c.redactor = ->(meta) { meta.except(:secret) } }

      record_event!(
        event_type: "test.redact",
        name: "x",
        duration_ms: 1,
        metadata: { secret: "password123", safe: "visible" }
      )

      event = SolidOps::Event.last
      meta = event.metadata
      expect(meta).not_to have_key("secret")
      expect(meta["safe"]).to eq("visible")
    end

    it "truncates large metadata" do
      SolidOps.configure { |c| c.max_payload_bytes = 50 }

      record_event!(
        event_type: "test.truncate",
        name: "x",
        duration_ms: 1,
        metadata: { big: "x" * 1000 }
      )

      event = SolidOps::Event.last
      expect(event.metadata["truncated"]).to be true
    end

    it "handles record errors gracefully" do
      allow(SolidOps::Event).to receive(:create!).and_raise(ActiveRecord::StatementInvalid, "DB gone")

      expect do
        record_event!(event_type: "test.fail", name: "x", duration_ms: 1, metadata: {})
      end.not_to raise_error
    end

    it "resets the recording flag even on error" do
      allow(SolidOps::Event).to receive(:create!).and_raise(StandardError, "oops")

      record_event!(event_type: "test.err", name: "x", duration_ms: 1, metadata: {})
      expect(Thread.current[:solid_ops_recording]).to be false
    end

    it "generates a correlation_id if none exists" do
      SolidOps::Current.correlation_id = nil

      record_event!(event_type: "test.autocorr", name: "x", duration_ms: 1, metadata: {})

      event = SolidOps::Event.last
      expect(event.correlation_id).to match(/\A[0-9a-f-]{36}\z/)
    end
  end

  describe "enqueue notifications" do
    let(:job_class) do
      stub_const("ReportJob", Class.new(ActiveJob::Base) { def perform(*); end })
    end
    let(:enqueued) { SolidOps::Event.for_type("job.enqueue").chronological }

    it "records an immediate enqueue" do
      job_class.perform_later(1)

      expect(enqueued.map(&:name)).to eq(["ReportJob"])
      expect(enqueued.first.metadata).to include("queue" => "default", "scheduled_at" => nil)
    end

    it "records a delayed enqueue with its scheduled time" do
      run_at = Time.utc(2030, 1, 1, 12)
      job_class.set(wait_until: run_at).perform_later(1)

      expect(enqueued.map(&:name)).to eq(["ReportJob"])
      expect(enqueued.first.metadata).to include("scheduled_at" => "2030-01-01T12:00:00.000Z")
    end

    it "records every job of perform_all_later with one insert" do
      inserts = 0
      counter = ->(*, payload) { inserts += 1 if payload[:sql].match?(/\AINSERT INTO .solid_ops_events/) }

      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
        ActiveJob.perform_all_later(Array.new(3) { |i| job_class.new(i) })
      end

      expect(enqueued.map { |event| event.metadata["arguments"] }).to contain_exactly([0], [1], [2])
      expect(inserts).to eq(1)
    end

    it "never records the arguments of a job with log_arguments = false" do
      job_class.log_arguments = false
      job_class.perform_later("123-45-6789")
      ActiveJob.perform_all_later(job_class.new("123-45-6789"))
      job_class.perform_now("123-45-6789")

      events = SolidOps::Event.where(name: "ReportJob")
      expect(events.pluck(:event_type)).to include("job.enqueue", "job.perform_start", "job.perform")
      expect(events.pluck(:metadata).to_json).not_to include("123-45")
      expect(events.pluck(:metadata)).to all(include("job_id"))
    end

    it "skips perform_all_later when nothing is sampled" do
      SolidOps.configure { |c| c.sample_rate = 0.0 }

      expect { ActiveJob.perform_all_later([job_class.new(1)]) }.not_to change(SolidOps::Event, :count)
    end
  end

  describe "long names" do
    it "shortens names to what a MySQL string column holds" do
      described_class.send(:record_event!, event_type: "cache.read", name: "k" * 400, duration_ms: 1, metadata: {})

      expect(SolidOps::Event.last.name.length).to eq(255)
    end
  end

  describe "safe_serialize" do
    def safe_serialize(obj)
      described_class.send(:safe_serialize, obj)
    end

    it "passes through primitives" do
      expect(safe_serialize("hello")).to eq("hello")
      expect(safe_serialize(42)).to eq(42)
      expect(safe_serialize(nil)).to be_nil
      expect(safe_serialize(true)).to be true
      expect(safe_serialize(false)).to be false
    end

    it "recursively serializes hashes" do
      result = safe_serialize({ a: { b: 1 } })
      expect(result).to eq({ a: { b: 1 } })
    end

    it "recursively serializes arrays" do
      result = safe_serialize([1, [2, 3]])
      expect(result).to eq([1, [2, 3]])
    end

    it "converts unknown objects to strings" do
      obj = Object.new
      result = safe_serialize(obj)
      expect(result).to be_a(String)
    end
  end

  describe "bytesize" do
    def bytesize(val)
      described_class.send(:bytesize, val)
    end

    it "returns nil for nil" do
      expect(bytesize(nil)).to be_nil
    end

    it "returns byte size for strings" do
      expect(bytesize("hello")).to eq(5)
    end

    it "converts non-strings and measures" do
      expect(bytesize(12_345)).to eq(5) # "12345".bytesize
    end
  end
end
