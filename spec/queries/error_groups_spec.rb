# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::ErrorGroups do
  subject(:groups) { described_class.new.groups }

  before do
    create_job(class_name: "AJob", state: "failed", error: KeyError.new("User 12 has no 'name'"))
    create_job(class_name: "BJob", state: "failed", error: KeyError.new("User 99 has no 'email'"))
    create_job(class_name: "AJob", state: "failed", error: ArgumentError.new("User 12 has no 'name'"))
  end

  it "groups by class and message, ignoring ids and quoted values" do
    expect(groups.map { |group| [group.exception_class, group.failures, group.job_classes] })
      .to eq([["KeyError", 2, %w[AJob BJob]], ["ArgumentError", 1, %w[AJob]]])
  end

  it "finds the jobs of a group" do
    expect(described_class.new.job_ids_for(groups.first.fingerprint)).to match_array(SolidQueue::Job.first(2).map(&:id))
  end

  it "says when it looked at part of the failures" do
    stub_const("#{described_class}::SAMPLE_SIZE", 2)

    expect(described_class.new).to be_sampled
  end
end
