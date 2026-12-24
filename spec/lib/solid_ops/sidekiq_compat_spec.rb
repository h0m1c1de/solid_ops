# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::SidekiqCompat do
  let(:job_class) do
    stub_const("ReportJob", Class.new(ActiveJob::Base) do
      include SolidOps::SidekiqCompat

      def perform(*) = jid
    end)
  end

  let(:enqueued) { job_class.queue_adapter.enqueued_jobs }

  before { job_class.queue_adapter = ActiveJob::QueueAdapters::TestAdapter.new }

  it "enqueues with perform_async and returns the job id" do
    id = job_class.perform_async(1, "a")

    expect(enqueued.last).to include("job_id" => id, "arguments" => [1, "a"])
  end

  it "takes an interval or a timestamp in perform_in and perform_at" do
    freeze_time do
      job_class.perform_in(5.minutes, 1)
      job_class.perform_at(1.day.from_now, 1)

      expect(enqueued.map { |job| job[:at] }).to eq([5.minutes.from_now.to_f, 1.day.from_now.to_f])
    end
  end

  it "enqueues many jobs with perform_bulk" do
    expect(job_class.perform_bulk([[1], [2], [3]], batch_size: 2).compact.uniq.size).to eq(3)
    expect(enqueued.map { |job| job["arguments"] }).to eq([[1], [2], [3]])
  end

  it "runs at once with perform_inline" do
    expect(job_class.perform_inline).to match(/\A\h{8}-/)
  end

  describe ".sidekiq_options" do
    it "sets the queue" do
      job_class.sidekiq_options queue: "reports"

      expect(job_class.new.queue_name).to eq("reports")
    end

    it "retries the given number of times, then raises" do
      job_class.sidekiq_options "retry" => 2
      job_class.define_method(:perform) { raise "boom" }
      job_class.queue_adapter.perform_enqueued_jobs = true
      job_class.queue_adapter.perform_enqueued_at_jobs = true

      expect { job_class.perform_later }.to raise_error("boom")
      expect(SolidOps::JobFailure.recent.pluck(:attempt)).to eq([3, 2, 1])
    end

    it "does not retry when retry is false" do
      job_class.sidekiq_options retry: false

      expect(job_class.rescue_handlers).to be_empty
    end

    it "waits longer after each attempt" do
      expect(described_class::RETRY_WAIT.call(1)).to be_between(15, 24)
      expect(described_class::RETRY_WAIT.call(11)).to be_between(10_015, 10_114)
    end

    it "rejects options it cannot honor" do
      expect { job_class.sidekiq_options lock: :until_executed }.to raise_error(ArgumentError, /does not support sidekiq_options lock/)
    end
  end
end
