# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::SlowJobs do
  def running_job(class_name, since)
    create_job(class_name: class_name, state: "claimed").tap { |job| job.claimed_execution.update!(created_at: since.ago) }
  end

  def record_runs(class_name, seconds, times: 5)
    times.times { SolidOps::Event.create!(event_type: "job.perform", name: class_name, duration_ms: seconds * 1000, occurred_at: 1.day.ago, metadata: {}) }
  end

  it "picks jobs that run for more than three times as long as usual, longest first" do
    record_runs("ReportJob", 60)
    slow = [5.minutes, 2.minutes, 10.minutes].map { |since| running_job("ReportJob", since) }

    found = described_class.new(slow).all
    expect(found.map(&:job)).to eq([slow.last, slow.first])
    expect(found.first).to have_attributes(usual: 60.0, elapsed: be_within(5).of(600))
  end

  it "says nothing about a class with few recorded runs" do
    record_runs("ReportJob", 1, times: 4)
    expect(described_class.new([running_job("ReportJob", 1.hour)]).all).to be_empty
  end

  it "leaves alone a short job, however fast it usually is" do
    record_runs("TinyJob", 0.01)
    job = running_job("TinyJob", 30.seconds)
    expect(described_class.new([job]).find(job)).to be_nil
  end
end
