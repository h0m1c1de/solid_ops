# frozen_string_literal: true

require "rails_helper"

RSpec.describe "What needs attention", type: :request do
  def page
    Nokogiri::HTML(response.body)
  end

  def titles
    get "/solid_ops"
    page.css(".needs strong").map(&:text)
  end

  def keep_healthy
    %w[Worker Dispatcher].each { |kind| create_process(kind: kind) }
  end

  it "reports processes that are gone" do
    create_job
    expect(titles).to eq(["No worker is running", "No dispatcher is running"])
  end

  it "says that nothing needs anyone when all is well" do
    keep_healthy
    create_job

    expect(titles).to be_empty
    expect(page.at_css(".calm")).to be_present
  end

  it "names recent errors by cause, with a link to the cause" do
    keep_healthy
    2.times { create_job(state: "failed", error: KeyError.new("x")) }
    old = create_job(state: "failed", error: IOError.new("old"))
    old.failed_execution.update!(created_at: 2.hours.ago)

    expect(titles).to eq(["TestJob failed with KeyError"])
    expect(page.at_css(".needs .figure").text).to eq("2")
    expect(page.at_css(".needs a")["href"]).to include("/jobs/errors?group=")
  end

  it "offers to resume a paused queue only while jobs wait in it" do
    keep_healthy
    %w[mailers empty].each { |name| SolidQueue::Pause.create!(queue_name: name) }
    create_job(queue_name: "mailers")

    expect(titles).to eq(["The mailers queue is paused with jobs waiting"])
    expect(page.at_css(".needs form")["action"]).to eq("/solid_ops/queues/mailers/resume")
  end

  it "reports jobs that wait past the limit of the health check" do
    keep_healthy
    SolidOps.configuration.health_max_latency = 60
    travel_to(5.minutes.ago) { create_job(queue_name: "mailers") }

    expect(titles).to eq(["Jobs on mailers wait longer than your limit"])
  end

  it "drops a slow job that somebody expects, until it has run for twice as long" do
    keep_healthy
    job = create_job(class_name: "ReportJob", state: "claimed")
    job.claimed_execution.update!(created_at: 10.minutes.ago)
    5.times { SolidOps::Event.create!(event_type: "job.perform", name: "ReportJob", duration_ms: 1000, occurred_at: 1.day.ago, metadata: {}) }
    expect(titles).to eq(["ReportJob is running far longer than usual"])

    post "/solid_ops/jobs/#{job.id}/expect"
    expect(titles).to be_empty
    travel_to(11.minutes.from_now) { expect(titles).to include("ReportJob is running far longer than usual") }
  end

  it "adds what extensions report, failures first" do
    keep_healthy
    create_job(queue_name: "mailers")
    SolidQueue::Pause.create!(queue_name: "mailers")
    SolidOps.extensions.attention { |view| [{ tone: "bad", figure: "1", title: "Disk full", label: "Open", path: view.solid_ops.root_path }] }

    expect(titles).to eq(["Disk full", "The mailers queue is paused with jobs waiting"])
  end
end
