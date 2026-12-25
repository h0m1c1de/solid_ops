# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::BatchDelete do
  before do
    stub_const("#{described_class}::BATCH_SIZE", 2)
    5.times { |i| SolidOps::Event.create!(event_type: "cache.read", name: i.to_s, occurred_at: i.days.ago) }
  end

  it "deletes the whole scope in batches and leaves the rest" do
    statements = []
    subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |event| statements << event.payload[:sql] }

    expect(described_class.call(SolidOps::Event.where(occurred_at: ..12.hours.ago))).to eq(4)
    expect(SolidOps::Event.pluck(:name)).to eq(["0"])
    expect(statements.grep(/DELETE/).size).to eq(3)
  ensure
    ActiveSupport::Notifications.unsubscribe(subscriber)
  end

  it "stops after a batch once its time is up" do
    expect(described_class.call(SolidOps::Event.all, time_limit: 0)).to eq(2)
  end
end
