# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Health probe", type: :request do
  before { %w[Worker Dispatcher].each { |kind| create_process(kind: kind) } }

  def health
    get "/solid_ops/health"
    [response.status, response.parsed_body["failures"]]
  end

  it "answers without the dashboard's authentication" do
    SolidOps.configuration.auth_check = ->(_) { false }

    expect(health).to eq([200, []])
  end

  it "fails when no worker is alive" do
    SolidQueue::Process.where(kind: "Worker").update_all(last_heartbeat_at: 1.hour.ago)

    expect(health).to eq([503, ["worker"]])
  end

  it "fails when jobs wait too long, ignoring paused queues" do
    SolidOps.configuration.health_max_latency = 60
    create_job.ready_execution.update!(created_at: 5.minutes.ago)
    expect(health).to eq([503, ["latency"]])

    SolidQueue::Pause.create!(queue_name: "default")
    expect(health).to eq([200, []])
  end

  it "reports a database that cannot be read" do
    allow(SolidQueue::Process).to receive(:where).and_raise(ActiveRecord::ConnectionNotEstablished)

    expect(health).to eq([503, ["database"]])
  end
end
