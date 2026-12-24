# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::Unique do
  let(:job_class) do
    stub_const("SyncJob", Class.new(ActiveJob::Base) do
      include SolidOps::Unique

      unique_for 30.minutes, key: ->(id, **) { id }

      def perform(*, **); end
    end)
  end

  it "refuses a second pending job with the same key" do
    expect(job_class.perform_later(1)).to be_truthy
    expect(job_class.perform_later(1, note: "other")).to be(false)
    expect(job_class.perform_later(2)).to be_truthy
  end

  it "frees the key once the job runs" do
    job = job_class.perform_later(1)
    job.perform_now

    expect(job_class.perform_later(1)).to be_truthy
  end

  it "frees the key after the time limit" do
    job_class.perform_later(1)

    travel_to(31.minutes.from_now) { expect(job_class.perform_later(1)).to be_truthy }
  end

  it "counts the time limit from the scheduled start" do
    job_class.set(wait: 2.hours).perform_later(1)

    travel_to(2.hours.from_now) { expect(job_class.perform_later(1)).to be(false) }
  end

  it "uses every argument when there is no key" do
    job_class.unique_for 1.hour
    job_class.perform_later(1)

    expect(job_class.perform_later(1)).to be(false)
    expect(job_class.perform_later(1, note: "other")).to be_truthy
  end

  it "frees the key when the enqueue is aborted by a later callback" do
    job_class.before_enqueue { throw :abort }
    job_class.perform_later(1)

    expect(SolidOps::UniqueLock.count).to eq(0)
  end

  it "frees the key when the adapter raises" do
    allow(job_class.queue_adapter).to receive(:enqueue).and_raise("down")

    expect { job_class.perform_later(1) }.to raise_error("down")
    expect(SolidOps::UniqueLock.count).to eq(0)
  end
end
