# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Job failure history" do
  let(:job_class) do
    stub_const("BrokenJob", Class.new(ActiveJob::Base) { def perform = raise(ArgumentError, "bad \u0000 input") })
  end

  it "records each failed attempt" do
    job = job_class.new

    expect { job.perform_now }.to raise_error(ArgumentError)
    expect(SolidOps::JobFailure.for_job(job.job_id).first).to have_attributes(
      job_class: "BrokenJob", queue_name: "default", attempt: 1, exception_class: "ArgumentError",
      message: "bad  input", backtrace: include("job_failure_recording_spec.rb")
    )
  end

  it "records nothing while SolidOps is disabled" do
    SolidOps.configuration.enabled = false

    expect { job_class.new.perform_now }.to raise_error(ArgumentError)
    expect(SolidOps::JobFailure.count).to eq(0)
  end
end
