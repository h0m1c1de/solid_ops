# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::Recorder do
  subject(:recorder) { described_class.new }

  let(:row) { { event_type: "cache.read", name: "key", occurred_at: Time.current, metadata: {} } }

  after { recorder.instance_variable_get(:@thread)&.kill }

  context "when recording is synchronous" do
    it "writes at once" do
      expect { recorder.push("SolidOps::Event", [row]) }.to change(SolidOps::Event, :count).by(1)
    end

    it "keeps errors away from the application" do
      expect(Rails.logger).to receive(:warn).with(/Failed to record 1 rows/)
      expect { recorder.push("SolidOps::Event", [{ nope: 1 }]) }.not_to raise_error
    end
  end

  context "when recording is buffered" do
    before do
      SolidOps.configuration.async_recording = true
      SolidOps.configuration.flush_interval = 60
    end

    it "holds rows until the flush" do
      expect { recorder.push("SolidOps::Event", [row, row]) }.not_to change(SolidOps::Event, :count)
      expect { recorder.flush }.to change(SolidOps::Event, :count).by(2)
      expect { recorder.flush }.not_to change(SolidOps::Event, :count)
    end

    it "drops and counts rows past the limit" do
      stub_const("#{described_class}::MAX_BUFFER", 2)
      recorder.push("SolidOps::Event", [row] * 5)

      expect(recorder.dropped).to eq(3)
      expect { recorder.flush }.to change(SolidOps::Event, :count).by(2)
    end

    it "flushes on its own after the interval" do
      SolidOps.configuration.flush_interval = 0.01
      flushed = Queue.new
      allow(recorder).to receive(:flush) { flushed << true }
      recorder.push("SolidOps::Event", [row])

      expect(flushed.pop(timeout: 5)).to be(true)
    end

    it "flushes early when a burst fills the buffer" do
      stub_const("#{described_class}::EARLY_FLUSH", 3)
      flushed = Queue.new
      allow(recorder).to receive(:flush) { flushed << recorder.instance_variable_set(:@buffer, []) }
      recorder.push("SolidOps::Event", [row] * 3)

      expect(flushed.pop(timeout: 5)).to be_empty
    end

    it "logs dropped rows once" do
      stub_const("#{described_class}::MAX_BUFFER", 2)
      recorder.push("SolidOps::Event", [row] * 5)

      expect(Rails.logger).to receive(:warn).with(/Dropped 3 rows/).once
      2.times { recorder.flush }
    end

    it "leaves rows inherited by a fork to the parent" do
      recorder.push("SolidOps::Event", [row])
      allow(Process).to receive(:pid).and_return(-1)

      expect { recorder.flush }.not_to change(SolidOps::Event, :count)
    end
  end
end
