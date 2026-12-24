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

    expect(described_class.new(scope, "discard").call).to eq(1)
  end

  it "rejects unknown operations" do
    expect { described_class.new(scope, "drop") }.to raise_error(ArgumentError)
  end
end
