# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::QueueLanes do
  subject(:lanes) { described_class.new }

  let(:by_name) { lanes.lanes.index_by(&:name) }

  it "lists every queue by name, a paused one without jobs included" do
    create_job(queue_name: "mailers")
    create_job(queue_name: "default", state: "finished")
    SolidQueue::Pause.create!(queue_name: "webhooks")

    expect(lanes.lanes.map { |lane| [lane.name, lane.paused] }).to eq([["default", false], ["mailers", false], ["webhooks", true]])
  end

  it "counts the jobs of each queue by state" do
    %w[ready ready scheduled claimed failed].each { |state| create_job(state: state) }
    10.times { create_job(state: "finished") }
    create_job(state: "finished", finished_at: 1.hour.ago)
    lane = by_name["default"]

    expect([lane.ready, lane.scheduled, lane.running.size, lane.failed, lane.per_minute]).to eq([2, 1, 1, 1, 2])
    expect(lanes.total(:ready)).to eq(2)
  end

  it "measures the wait of the oldest ready job" do
    travel_to(10.minutes.ago) { create_job }
    create_job(queue_name: "empty", state: "finished")

    expect(by_name["default"].wait).to be_within(5).of(600)
    expect(by_name["empty"].wait).to be_nil
  end

  it "asks the same number of queries for one queue and for many jobs" do
    count = lambda do
      queries = 0
      ActiveSupport::Notifications.subscribed(->(*) { queries += 1 }, "sql.active_record") do
        described_class.new.then { |fresh| [fresh.lanes, fresh.slow] }
      end
      queries
    end
    create_job(state: "claimed")
    count.call
    single = count.call
    4.times { create_job(state: "claimed") }

    expect(count.call).to eq(single)
  end

  it "does not count finished jobs that the application deletes at once" do
    allow(SolidQueue).to receive(:preserve_finished_jobs).and_return(false)
    create_job(state: "finished")

    expect(lanes).not_to be_rates
    expect(by_name["default"].per_minute).to eq(0)
  end
end
