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

  it "runs at once with perform_inline and raises the error of a failed job" do
    expect(job_class.perform_inline).to match(/\A\h{8}-/)

    job_class.define_method(:perform) { raise "boom" }
    expect { job_class.perform_sync }.to raise_error("boom")
    expect(enqueued).to be_empty
  end

  it "turns symbols into strings, as a trip through JSON does" do
    job_class.perform_async({ id: 1, tags: [:a], nested: { b: :c } }, :now)
    job_class.perform_bulk([[{ id: 1 }]])

    expect(ActiveJob::Arguments.deserialize(enqueued.first["arguments"]))
      .to eq([{ "id" => 1, "tags" => ["a"], "nested" => { "b" => "c" } }, "now"])
    expect(ActiveJob::Arguments.deserialize(enqueued.last["arguments"])).to eq([{ "id" => 1 }])
  end

  it "lets a Sidekiq process run the jobs that are left in Redis" do
    exhausted = job_class.sidekiq_retries_exhausted { :discard }
    job = job_class.new
    job.jid = "abc123"
    job._context = Object.new

    expect(job.perform).to eq("abc123")
    expect([job.sidekiq_retry_in_block, job.sidekiq_retries_exhausted_block]).to eq([nil, exhausted])
  end

  describe ".set" do
    it "enqueues with options for one call" do
      freeze_time do
        job_class.set(queue: "low").perform_in(5.minutes, 1)
        job_class.set("queue" => "high").set(wait: 1.minute).perform_async(2)
        job_class.set(queue: "bulk").perform_bulk([[3]])

        expect(enqueued.map { |job| [job[:queue], job[:at], job["arguments"]] })
          .to eq([["low", 5.minutes.from_now.to_f, [1]], ["high", 1.minute.from_now.to_f, [2]], ["bulk", nil, [3]]])
      end
    end

    it "still works with perform_later" do
      job_class.set(queue: "low").perform_later(id: 1)

      expect(enqueued.last[:queue]).to eq("low")
    end

    it "rejects options that Active Job would ignore" do
      expect { job_class.set(retry: false) }.to raise_error(ArgumentError, /does not support set retry/)
    end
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

    it "does not retry when retry is false, even when the parent class does" do
      job_class.sidekiq_options retry: 10
      child = stub_const("OnceJob", Class.new(job_class) { sidekiq_options retry: false })
      child.define_method(:perform) { raise "boom" }

      expect { child.perform_now }.to raise_error("boom")
      expect(enqueued).to be_empty
    end

    it "waits longer after each attempt" do
      expect(described_class::Retries::RETRY_WAIT.call(1)).to be_between(15, 24)
      expect(described_class::Retries::RETRY_WAIT.call(11)).to be_between(10_015, 10_114)
    end

    it "rejects options it cannot honor" do
      expect { job_class.sidekiq_options lock: :until_executed }.to raise_error(ArgumentError, /does not support sidekiq_options lock/)
    end
  end

  describe "retries" do
    def fail_with(error, executions: 0)
      job_class.define_method(:perform) { |*| raise error }
      job = job_class.new(7)
      job.executions = executions
      job.perform_now
    end

    it "retries 25 times without a retry option" do
      fail_with("boom", executions: 24)
      expect(enqueued.size).to eq(1)

      expect { fail_with("boom", executions: 25) }.to raise_error("boom")
      expect(enqueued.size).to eq(1)
    end

    it "keeps discard_on for a specific error in the parent class" do
      parent = Class.new(ActiveJob::Base) { discard_on KeyError }
      child = stub_const("ChildJob", Class.new(parent) { include SolidOps::SidekiqCompat })
      child.queue_adapter = job_class.queue_adapter
      child.define_method(:perform) { raise KeyError }

      child.perform_now
      expect(enqueued).to be_empty
    end

    it "wins over retry_on StandardError in the parent class" do
      parent = Class.new(ActiveJob::Base) { retry_on StandardError }
      child = stub_const("ChildJob", Class.new(parent) { include SolidOps::SidekiqCompat })
      child.sidekiq_options retry: false
      child.define_method(:perform) { raise "boom" }

      expect { child.perform_now }.to raise_error("boom")
    end

    it "waits as long as sidekiq_retry_in says, with Sidekiq's jitter" do
      calls = []
      job_class.sidekiq_retry_in { |count, error, job| calls.push([count, error.message, job["args"]]) && 60 }

      freeze_time do
        fail_with("boom", executions: 2)

        expect(calls).to eq([[2, "boom", [7]]])
        expect(enqueued.last[:at] - Time.current.to_f).to be_between(60, 89)
      end
    end

    it "uses the default wait when sidekiq_retry_in returns nil or fails" do
      [-> {}, -> { raise "oops" }].each do |body|
        job_class.sidekiq_retry_in { body.call }

        freeze_time do
          fail_with("boom")
          expect(enqueued.last[:at] - Time.current.to_f).to be_between(15, 24)
        end
      end
    end

    it "drops the job without a trace on :discard" do
      exhausted = false
      job_class.sidekiq_retry_in { :discard }
      job_class.sidekiq_retries_exhausted { exhausted = true }

      expect { fail_with("boom") }.not_to raise_error
      expect([exhausted, enqueued]).to eq([false, []])
    end

    it "stops at once on :kill and calls sidekiq_retries_exhausted" do
      payload = nil
      job_class.sidekiq_retry_in { :kill }
      job_class.sidekiq_retries_exhausted { |job, error| payload = [job, error.message] }

      expect { fail_with("boom") }.to raise_error("boom")
      expect(payload).to match([a_hash_including("class" => "ReportJob", "args" => [7], "error_message" => "boom", "retry_count" => 0), "boom"])
    end

    it "keeps no failed job with dead: false or when the exhausted block returns :discard" do
      job_class.sidekiq_options retry: 0, dead: false
      expect { fail_with("boom") }.not_to raise_error

      job_class.sidekiq_options dead: true
      expect { fail_with("boom") }.to raise_error("boom")

      job_class.sidekiq_retries_exhausted { :discard }
      expect { fail_with("boom") }.not_to raise_error
    end

    it "runs after_discard when it gives up" do
      discarded = []
      job_class.after_discard { |job, error| discarded << [job.jid.present?, error.message] }
      job_class.sidekiq_options retry: 0

      expect { fail_with("boom") }.to raise_error("boom")
      expect(discarded).to eq([[true, "boom"]])
    end
  end
end
