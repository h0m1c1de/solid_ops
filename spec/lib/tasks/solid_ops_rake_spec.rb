# frozen_string_literal: true

require "rails_helper"
require "rake"

RSpec.describe "SolidOps rake tasks" do
  # Loaded once, because loading a file again resets its coverage.
  before(:context) do
    @previous = Rake.application
    Rake.application = Rake::Application.new
    Rails.application.load_tasks
  end

  after(:context) { Rake.application = @previous }

  after { Rake::Task.tasks.each(&:reenable) }

  def run(task)
    Rake::Task["solid_ops:#{task}"].invoke
  end

  it "remove hidden arguments, and run once for each call" do
    allow(SolidOps::Event).to receive(:redact_arguments!).and_return(2)

    expect { run("redact_arguments") }.to output("SolidOps: removed the arguments from 2 events\n").to_stdout
    expect(SolidOps::Event).to have_received(:redact_arguments!).once
  end

  it "purge old rows" do
    SolidOps::Event.create!(event_type: "job.perform", name: "Old", occurred_at: 1.year.ago)
    expect { run("purge") }.to output(/Purged rows older than/).to_stdout
    expect(SolidOps::Event.where(name: "Old")).to be_empty
  end

  it "keep everything when no retention period is set" do
    SolidOps.configuration.retention_period = nil
    SolidOps::Event.create!(event_type: "job.perform", name: "Old", occurred_at: 1.year.ago)
    expect { run("purge") }.to output(/No retention_period/).to_stdout
    expect(SolidOps::Event.where(name: "Old")).to exist
  end

  it "exit with an error when no worker is alive" do
    expect { run("health") }.to raise_error(SystemExit).and output(/failing \(worker, dispatcher/).to_stderr
  end

  it "report health when workers are alive" do
    %w[Worker Dispatcher].each do |kind|
      SolidQueue::Process.create!(kind: kind, name: kind, pid: 1, hostname: "host", last_heartbeat_at: Time.current)
    end
    expect { run("health") }.to output("SolidOps: ok\n").to_stdout
  end

  it "count events by type" do
    2.times { SolidOps::Event.create!(event_type: "cache.read", name: "k", occurred_at: Time.current) }
    expect { run("stats") }.to output(/Total events: 2.*cache\.read: 2/m).to_stdout
  end

  it "list what a move from Sidekiq has to change" do
    allow(SolidOps::SidekiqScan).to receive(:new).and_return(instance_double(SolidOps::SidekiqScan, report: "Nothing to change"))
    expect { run("sidekiq_scan") }.to output("Nothing to change\n").to_stdout
  end
end
