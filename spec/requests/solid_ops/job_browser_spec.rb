# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Job browser", type: :request do
  def page
    Nokogiri::HTML(response.body)
  end

  describe "GET /jobs" do
    it "names the state of each job" do
      %w[ready scheduled claimed failed finished].each { |state| create_job(class_name: "#{state.capitalize}Job", state: state) }
      get "/solid_ops/jobs"

      expect(page.css("main tbody tr").map { |row| [row.at_css("td.wide a").text, row.at_css(".state").text] }).to eq(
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

      expect(page.css(".causes a").map { |cause| cause.text.squish }).to contain_exactly(a_string_matching(/\A2 KeyError\s?TestJob/))
    end

    it "shows one cause at a time, with the code that raised it left to the backtrace" do
      create_job(state: "failed", error: IOError.new("closed"))
      job = create_job(state: "failed", error: KeyError.new("missing"))
      get "/solid_ops/jobs/errors", params: { group: SolidOps::ErrorGroups.fingerprint(job.failed_execution) }

      expect(page.at_css(".cause h2").text).to eq("missing")
      expect(page.css(".fix button").map(&:text)).to eq(%w[Retry Discard])
    end

    it "retries one job first, then offers the rest" do
      jobs = Array.new(3) { create_job(state: "failed", error: KeyError.new("x")) }
      group = SolidOps::ErrorGroups.fingerprint(jobs.first.failed_execution)
      get "/solid_ops/jobs/errors"
      expect(page.css(".fix button").map(&:text)).to eq(["Retry one first", "Retry all 3", "Discard"])

      post "/solid_ops/jobs/bulk", params: { operation: "retry", fingerprint: group, only: jobs.last.id }
      expect(jobs.map { |job| job.reload.failed? }).to eq([true, true, false])
      follow_redirect!
      expect(page.at_css(".fix.running").text).to include("Job #{jobs.last.id} is in line now.")

      jobs.last.ready_execution.destroy!
      jobs.last.update!(finished_at: Time.current)
      get response.request.fullpath
      expect(page.css(".fix.finished button").map(&:text)).to eq(["Retry the other 2", "Discard"])
    end

    it "still tells the result when the retried job was the only one of its cause" do
      job = create_job(state: "failed", error: KeyError.new("x"))
      group = SolidOps::ErrorGroups.fingerprint(job.failed_execution)
      post "/solid_ops/jobs/bulk", params: { operation: "retry", fingerprint: group, only: job.id }
      follow_redirect!
      expect(page.at_css(".notice").text).to include("is on its way again")

      job.reload.ready_execution.destroy!
      SolidQueue::FailedExecution.create!(job: job, exception: IOError.new("closed"))
      get response.request.fullpath
      expect(page.at_css(".notice.alert").text).to include("failed again, for another reason")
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

      expect(page.at_css("main").text.squish).to include("KeyError <b>missing</b>").and include("25%").and match(/Attempt 2 failed ?IOError/)
    end
  end

  describe "GET /jobs?job=" do
    it "shows a job beside the list and keeps the filters" do
      job = create_job(state: "claimed", queue_name: "mail", args: ["order 7"])
      get "/solid_ops/jobs", params: { queue: "mail", job: job.id }

      expect(page.at_css("#panel").text).to include("order 7", "Running now")
      expect(page.at_css("#panel a[data-close]")["href"]).to eq("/solid_ops/jobs?queue=mail")
      expect(page.css("tr[aria-current]").size).to eq(1)
    end

    it "says when the job is gone" do
      get "/solid_ops/jobs", params: { job: 1 }
      expect(page.at_css("#panel").text).to include("is gone")
    end
  end

  describe "POST /jobs/bulk" do
    it "applies to checked jobs only" do
      jobs = Array.new(3) { create_job(state: "failed") }
      post "/solid_ops/jobs/bulk", params: { operation: "retry", ids: jobs.first(2).map(&:id) }

      expect(jobs.map { |job| job.reload.failed? }).to eq([false, false, true])
      expect(flash[:notice]).to eq("2 jobs queued for retry.")
    end

    it "applies to one group of errors" do
      job = create_job(state: "failed", error: KeyError.new("x"))
      other = create_job(state: "failed", error: IOError.new("x"))
      post "/solid_ops/jobs/bulk", params: { operation: "retry", fingerprint: SolidOps::ErrorGroups.fingerprint(job.failed_execution) }

      expect([job, other].map { |record| record.reload.failed? }).to eq([false, true])
      expect(flash[:notice]).to eq("1 job queued for retry.")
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
