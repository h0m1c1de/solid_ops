# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::ChartsHelper, type: :helper do
  before { helper.extend(SolidOps::ApplicationHelper) }

  it "lets a block stand for more jobs as lines grow" do
    expect([0, 160, 161, 1_600, 1_601].map { |longest| helper.block_unit(longest) }).to eq([1, 1, 10, 10, 100])
  end

  it "draws a block for every started unit" do
    expect(helper.queue_blocks(41, 10).scan("M").size).to eq(5)
    expect(helper.queue_blocks(0, 10)).to be_nil
  end

  it "marks where a job usually ends, and says it in words" do
    slow = SolidOps::SlowJobs::SlowJob.new(job: nil, elapsed: 400.0, usual: 100.0)

    expect(helper.overrun_bar(slow)).to include('x1="25.0"', "6m 40s so far, 1m 40s is usual")
  end
end
