# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::BulkJobAction do
  let(:scope) { SolidQueue::Job.all }

  it "retries failed jobs only" do
    failed = create_job(state: "failed")
    create_job(state: "scheduled")

    expect(described_class.new(scope, "retry").call).to eq(1)
    expect(failed.reload).to be_ready
  end

  it "discards waiting and failed jobs, and leaves running and finished ones" do
    %w[ready scheduled failed].each { |state| create_job(state: state) }
    kept = %w[claimed finished].map { |state| create_job(state: state) }

    expect(described_class.new(scope, "discard").call).to eq(3)
    expect(SolidQueue::Job.all).to match_array(kept)
  end

  it "stops at the limit" do
    stub_const("#{described_class}::LIMIT", 1)
    2.times { create_job(state: "failed") }

    action = described_class.new(scope, "discard")
    expect(action.call).to eq(1)
    expect(action).to be_stopped_early
  end

  it "stops when its time is up and says so" do
    stub_const("#{described_class}::BATCH_SIZE", 1)
    stub_const("#{described_class}::TIME_LIMIT", 0.05)
    2.times { create_job(state: "failed") }
    allow(SolidQueue::FailedExecution).to receive(:retry_all).and_wrap_original do |original, jobs|
      original.call(jobs).tap { sleep 0.06 }
    end
    action = described_class.new(scope, "retry")

    expect(action.call).to eq(1)
    expect(action).to be_stopped_early
  end

  it "does not report an early stop when everything was changed" do
    create_job(state: "failed")
    action = described_class.new(scope, "retry")

    expect { action.call }.not_to change(action, :stopped_early?).from(false)
  end

  it "rejects unknown operations" do
    expect { described_class.new(scope, "drop") }.to raise_error(ArgumentError)
  end
end
