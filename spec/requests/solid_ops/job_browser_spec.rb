# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Job browser", type: :request do
  let(:page) { Nokogiri::HTML(response.body) }

  def rows
    page.css("main tbody tr").map { |row| row.text.squish }
  end

  describe "GET /jobs" do
    it "names the state of each job" do
      %w[ready scheduled claimed failed finished].each { |state| create_job(class_name: "#{state.capitalize}Job", state: state) }
      get "/solid_ops/jobs"

      expect(rows.map { |row| row.split.values_at(0, 2) }).to eq(
        [%w[FinishedJob finished], %w[FailedJob failed], %w[ClaimedJob running], %w[ScheduledJob scheduled], %w[ReadyJob ready]]
      )
    end

    it "runs the same number of queries for one job and for many" do
      count = lambda do
        queries = 0
        counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get "/solid_ops/jobs" }
        queries
      end
      create_job(state: "failed")
      get "/solid_ops/jobs"
      single = count.call
      5.times { create_job(state: "failed") }

      expect(count.call).to eq(single)
    end

    it "offers bulk actions for the filtered state and keeps the filters" do
      create_job(state: "failed", queue_name: "mail")
      get "/solid_ops/jobs", params: { state: "failed", queue: "mail" }

      form = page.at_css("form[action$='/jobs/bulk']")
      expect(form.css("input[type=hidden]").to_h { |input| [input["name"], input["value"]] })
        .to include("state" => "failed", "queue" => "mail", "operation" => "retry")
    end

    it "stops counting at the cap" do
      stub_const("SolidOps::ApplicationController::COUNT_CAP", 30)
      35.times { create_job }
      get "/solid_ops/jobs"

      expect(page.at_css(".pages").text).to include("30+ in total")
    end
  end

  describe "GET /jobs/errors" do
    it "shows one row per cause" do
      2.times { |n| create_job(state: "failed", error: KeyError.new("row #{n}")) }
      get "/solid_ops/jobs/errors"

      expect(rows).to contain_exactly(a_string_matching(/\A2 KeyError row \d TestJob/))
    end

    it "says when there are none" do
      get "/solid_ops/jobs/errors"
      expect(response.body).to include("No failed jobs.")
    end
  end

  describe "GET /jobs/:id" do
    it "shows the error, progress and earlier attempts" do
      job = create_job(state: "failed", error: KeyError.new("<b>missing</b>"))
      active_job = instance_double(ActiveJob::Base, job_id: job.active_job_id, class: Class, queue_name: "default", executions: 2)
      SolidOps::JobFailure.create!(SolidOps::JobFailure.attributes_from(active_job, IOError.new("closed")))
      SolidOps::JobStatus.track(active_job, state: "failed", progress: 1, total: 4)
      get "/solid_ops/jobs/#{job.id}"

      expect(page.at_css("main").text.squish).to include("KeyError <b>missing</b>").and include("25%").and match(/2 IOError closed/)
    end
  end

  describe "POST /jobs/bulk" do
    it "applies to one group of errors" do
      job = create_job(state: "failed", error: KeyError.new("x"))
      other = create_job(state: "failed", error: IOError.new("x"))
      post "/solid_ops/jobs/bulk", params: { operation: "retry", fingerprint: SolidOps::ErrorGroups.fingerprint(job.failed_execution) }

      expect([job, other].map { |record| record.reload.failed? }).to eq([false, true])
      expect(flash[:notice]).to eq("1 jobs queued for retry.")
    end

    it "applies to the current filters" do
      create_job(state: "failed", queue_name: "mail")
      kept = create_job(state: "failed")
      post "/solid_ops/jobs/bulk", params: { operation: "discard", state: "failed", queue: "mail" }

      expect(SolidQueue::Job.all).to eq([kept])
    end

    it "refuses unknown operations and requests that would match every job" do
      create_job
      [{ operation: "drop", state: "ready" }, { operation: "discard" }, { operation: "discard", state: "typo" }].each do |params|
        post "/solid_ops/jobs/bulk", params: params
        expect(response).to have_http_status(:bad_request)
      end
      expect(SolidQueue::Job.count).to eq(1)
    end
  end

  it "does not remove a running job" do
    job = create_job(state: "claimed")
    post "/solid_ops/jobs/#{job.id}/discard"
    delete "/solid_ops/jobs/#{job.id}"

    expect(flash[:alert]).to match(/is running/)
    expect(SolidQueue::Job.exists?(job.id)).to be(true)
  end
end
