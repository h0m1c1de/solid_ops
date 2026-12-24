# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::Trackable do
  let(:job_class) do
    stub_const("ImportJob", Class.new(ActiveJob::Base) do
      include SolidOps::Trackable

      def perform(outcome = nil)
        progress.at(1, total: 4, message: "row 1")
        raise "bad row" if outcome == :fail
      end
    end)
  end

  def status_of(job)
    SolidOps.status(job.job_id)
  end

  it "is queued after the enqueue" do
    expect(status_of(job_class.perform_later)).to have_attributes(state: "queued", job_class: "ImportJob", percent: nil)
  end

  it "is completed after a run, with the last progress" do
    job = job_class.new
    job.perform_now

    expect(status_of(job)).to have_attributes(state: "completed", progress: 1, total: 4, message: "row 1", percent: 100)
  end

  it "is failed after an error, which still surfaces" do
    job = job_class.new(:fail)

    expect { job.perform_now }.to raise_error("bad row")
    expect(status_of(job)).to have_attributes(state: "failed", percent: 25)
  end

  it "is nil for an unknown job" do
    expect(SolidOps.status("missing")).to be_nil
  end
end
