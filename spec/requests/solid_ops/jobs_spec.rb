# frozen_string_literal: true

require "rails_helper"

RSpec.describe "SolidOps::JobsController", type: :request do
  before do
    SolidOps.configure { |c| c.auth_check = nil }
    %i[@@_sq_available @@_sc_available @@_scb_available].each do |cv|
      SolidOps::ApplicationController.remove_class_variable(cv) if SolidOps::ApplicationController.class_variable_defined?(cv)
    end
  end

  let!(:job) do
    SolidQueue::Job.create!(
      queue_name: "default",
      class_name: "TestJob",
      arguments: { "job_class" => "TestJob", "arguments" => ["hello"] },
      created_at: Time.current
    )
  end

  describe "GET /solid_ops/jobs/:id" do
    it "shows job details" do
      get "/solid_ops/jobs/#{job.id}"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("TestJob")
    end
  end

  describe "GET /solid_ops/jobs/running" do
    it "returns running jobs page" do
      get "/solid_ops/jobs/running"
      expect(response).to have_http_status(:ok)
    end

    context "with claimed executions" do
      before do
        process = SolidQueue::Process.create!(kind: "Worker", last_heartbeat_at: Time.current, pid: 1, hostname: "test", name: "w1", created_at: Time.current)
        SolidQueue::ClaimedExecution.create!(job: job, process: process, created_at: 2.minutes.ago)
      end

      it "lists running jobs" do
        get "/solid_ops/jobs/running"
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("TestJob")
      end
    end
  end

  describe "GET /solid_ops/jobs/failed" do
    it "returns failed jobs page" do
      get "/solid_ops/jobs/failed"
      expect(response).to have_http_status(:ok)
    end

    context "with failed executions" do
      before do
        SolidQueue::FailedExecution.create!(job: job, error: "RuntimeError: boom", created_at: Time.current)
      end

      it "lists failed jobs" do
        get "/solid_ops/jobs/failed"
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("TestJob")
      end
    end
  end

  describe "POST /solid_ops/jobs/:id/retry" do
    before do
      SolidQueue::FailedExecution.create!(job: job, error: "RuntimeError: boom", created_at: Time.current)
    end

    it "retries a failed job and redirects" do
      allow_any_instance_of(SolidQueue::Job).to receive(:retry)
      post "/solid_ops/jobs/#{job.id}/retry"
      expect(response).to redirect_to("/solid_ops/jobs/failed")
    end
  end

  describe "POST /solid_ops/jobs/:id/discard" do
    before do
      SolidQueue::FailedExecution.create!(job: job, error: "RuntimeError: boom", created_at: Time.current)
    end

    it "discards a failed job and redirects" do
      allow_any_instance_of(SolidQueue::FailedExecution).to receive(:discard)
      post "/solid_ops/jobs/#{job.id}/discard"
      expect(response).to redirect_to("/solid_ops/jobs/failed")
    end
  end

  describe "POST /solid_ops/jobs/:id/discard without failed execution" do
    it "handles job with no failed_execution gracefully" do
      post "/solid_ops/jobs/#{job.id}/discard"
      expect(response).to redirect_to("/solid_ops/jobs/failed")
    end
  end

  describe "changing every failed job" do
    let!(:failed) { Array.new(2) { create_job(state: "failed") } }

    it "retries them all" do
      post "/solid_ops/jobs/retry_all"

      expect(response).to redirect_to("/solid_ops/jobs/failed")
      expect(flash[:notice]).to eq("2 failed jobs queued for retry.")
      expect(failed.map(&:reload)).to all(be_ready)
    end

    it "discards them all" do
      post "/solid_ops/jobs/discard_all"

      expect(flash[:notice]).to eq("2 failed jobs discarded.")
      expect(SolidQueue::Job.where(id: failed)).to be_empty
    end

    it "says when there are more than one request can change" do
      stub_const("SolidOps::BulkJobAction::LIMIT", 1)
      post "/solid_ops/jobs/retry_all"

      expect(flash[:notice]).to eq("1 failed jobs queued for retry. More remain, so run it again.")
    end
  end

  describe "POST /solid_ops/jobs/clear_finished" do
    before { [2.days, 1.hour].each { |age| create_job(state: "finished", finished_at: age.ago) } }

    it "deletes and counts only jobs that are past the retention period" do
      post "/solid_ops/jobs/clear_finished"

      expect(response).to redirect_to("/solid_ops/queues")
      expect(flash[:notice]).to eq("1 finished jobs cleared.")
      expect(SolidQueue::Job.finished.count).to eq(1)
    end

    it "says when more remain" do
      create_job(state: "finished", finished_at: 2.days.ago)
      stub_const("SolidOps::BatchDelete::BATCH_SIZE", 1)
      stub_const("SolidOps::BulkJobAction::TIME_LIMIT", 0)
      post "/solid_ops/jobs/clear_finished"

      expect(flash[:notice]).to eq("1 finished jobs cleared. More remain, so run it again.")
    end
  end

  describe "DELETE /solid_ops/jobs/:id" do
    it "deletes a job and redirects" do
      delete "/solid_ops/jobs/#{job.id}"
      expect(response).to redirect_to("/solid_ops/queues")
      expect(flash[:notice]).to match(/deleted/)
      expect(SolidQueue::Job.exists?(job.id)).to be false
    end
  end
end
