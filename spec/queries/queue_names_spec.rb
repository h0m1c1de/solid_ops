# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::QueueNames do
  before { %w[mailers default mailers reports].each { |name| create_job(queue_name: name) } }

  it "names each queue once, in order" do
    expect(described_class.all).to eq(%w[default mailers reports])
  end

  it "stops at the limit" do
    stub_const("#{described_class}::LIMIT", 2)
    expect(described_class.all).to eq(%w[default mailers])
  end
end
