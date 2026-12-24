# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Batches", type: :request do
  let(:batch) { SolidQueue::Batch.create!(description: "Import", total_jobs: 3, metadata: { file: "a.csv" }) }
  let(:text) { Nokogiri::HTML(response.body).at_css("main").text.squish }

  before do
    job = create_job(batch_id: batch.id)
    SolidQueue::BatchExecution.find_or_create_by!(job_id: job.id, batch_id: batch.id)
  end

  it "lists batches with their progress" do
    get "/solid_ops/batches"
    expect(text).to match(/Import \w+ 75% 4/)
  end

  it "shows a batch and its jobs" do
    get "/solid_ops/batches/#{batch.id}"
    expect(text).to include("Still to finish1").and include("a.csv").and include("TestJob")
  end

  it "explains how to set batches up when they are missing" do
    allow(SolidQueue::Batch).to receive(:migrated?).and_return(false)
    get "/solid_ops/batches"

    expect(response).to have_http_status(:service_unavailable)
    expect(text).to include("solid_queue:update")
  end
end
