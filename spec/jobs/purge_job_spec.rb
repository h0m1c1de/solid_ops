# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::PurgeJob do
  let(:job) { ActiveJob::Base.new }

  before do
    SolidOps::Event.create!(event_type: "cache.read", name: "old", occurred_at: 8.days.ago)
    SolidOps::Event.create!(event_type: "cache.read", name: "new", occurred_at: 1.day.ago)
    [8, 1].each do |days|
      SolidOps::JobFailure.create!(SolidOps::JobFailure.attributes_from(job, RuntimeError.new).merge(failed_at: days.days.ago))
      SolidOps::JobStatus.create!(active_job_id: days.to_s, job_class: "A", state: "queued", updated_at: days.days.ago)
      SolidOps::UniqueLock.acquire?(digest: days.to_s, job: job, expires_at: (days - 2).days.ago)
    end
  end

  it "deletes old rows and expired locks only" do
    described_class.perform_now

    expect([SolidOps::Event.cache_events, SolidOps::JobFailure, SolidOps::JobStatus, SolidOps::UniqueLock].map(&:count)).to eq([1, 1, 1, 1])
  end

  it "keeps everything without a retention period" do
    SolidOps.configuration.retention_period = nil
    described_class.perform_now

    expect(SolidOps::Event.cache_events.count).to eq(2)
  end
end
