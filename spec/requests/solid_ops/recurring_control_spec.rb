# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Recurring task control", type: :request do
  let(:tasks) { SolidQueue::RecurringTask }

  before { stub_const("NightlyJob", Class.new(ActiveJob::Base) { def perform(*); end }) }

  def create_task(**changes)
    post "/solid_ops/recurring-tasks", params: { task: { key: "nightly.sync", job_class: "NightlyJob", schedule: "every day at 9am" }.merge(changes) }
  end

  it "adds a task with arguments" do
    create_task(arguments: "[1, 2]", queue: "low")

    expect(tasks.last).to have_attributes(key: "nightly.sync", class_name: "NightlyJob", arguments: [1, 2], queue_name: "low", static: false)
  end

  it "never accepts code to run" do
    create_task(job_class: "", command: "system('id')")

    expect(tasks.count).to eq(0)
  end

  it "explains what is wrong" do
    { { job_class: "Kernel" } => /not an Active Job class/, { arguments: "{}" } => /JSON array/, { arguments: "[" } => /Could not schedule/,
      { key: "" } => /key can't be blank/, { schedule: "whenever" } => /schedule/i }.each do |changes, message|
      create_task(**changes)
      expect(flash[:alert]).to match(message)
    end
    expect(tasks.count).to eq(0)
  end

  it "runs a task now" do
    create_task
    allow_any_instance_of(tasks).to receive(:enqueue).and_return(true, false)

    post "/solid_ops/recurring-tasks/nightly.sync/run"
    expect(flash[:notice]).to eq("Task 'nightly.sync' enqueued.")
  end

  it "says when a task could not be enqueued" do
    create_task
    allow_any_instance_of(tasks).to receive(:enqueue).and_return(false)

    post "/solid_ops/recurring-tasks/nightly.sync/run"
    expect(flash[:alert]).to match(/could not be enqueued/)
  end

  it "removes a task that was added at runtime" do
    create_task
    delete "/solid_ops/recurring-tasks/nightly.sync"

    expect(tasks.count).to eq(0)
  end

  it "points to the version that is needed when Solid Queue is older" do
    allow(SolidQueue).to receive(:respond_to?).and_call_original
    allow(SolidQueue).to receive(:respond_to?).with(:schedule_recurring_task).and_return(false)
    create_task

    expect(flash[:alert]).to match(/Solid Queue 1.4/)
  end
end
