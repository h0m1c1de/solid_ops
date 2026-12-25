# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::RetryTrial do
  { "ready" => "running", "claimed" => "running", "finished" => "finished", "failed" => "failed" }.each do |state, outcome|
    it "is #{outcome} while the job is #{state}" do
      expect(described_class.find(create_job(state: state).id.to_s).outcome).to eq(outcome)
    end
  end

  it "follows the job into the row of its next attempt" do
    first = create_job(state: "finished")
    second = create_job
    second.update!(active_job_id: first.active_job_id)

    expect(described_class.find(first.id)).to have_attributes(outcome: "retrying", job: second)
  end

  it "takes a row that is gone as finished" do
    expect(described_class.find(0)).to have_attributes(outcome: "finished", job: nil)
  end
end
