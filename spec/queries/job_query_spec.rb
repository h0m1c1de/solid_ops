# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::JobQuery do
  def matching(**params)
    described_class.new(params).scope.order(:id).to_a
  end

  it "finds jobs in each state" do
    jobs = %w[ready scheduled claimed failed finished].index_with { |state| create_job(state: state) }

    jobs.each { |state, job| expect(matching(state: state)).to eq([job]) }
    expect(matching(state: "nonsense").size).to eq(5)
  end

  it "combines queue, class and age" do
    job = create_job(class_name: "MailJob", queue_name: "mail")
    create_job(class_name: "MailJob", queue_name: "other")
    create_job(class_name: "MailJob", queue_name: "mail", created_at: 2.hours.ago)

    expect(matching(queue: "mail", job_class: "MailJob", period: "1h")).to eq([job])
  end

  it "finds failures by exception class" do
    job = create_job(state: "failed", error: ArgumentError.new("x"))
    create_job(state: "failed", error: RuntimeError.new("ArgumentError"))

    expect(matching(error: "ArgumentError")).to eq([job])
  end

  it "searches arguments literally" do
    job = create_job(args: ["50%_off"])
    create_job(args: ["50 is off"])

    expect(matching(q: "50%_off")).to eq([job])
  end

  it "searches by class and by job id" do
    job = create_job(class_name: "RareJob")
    create_job

    expect(matching(q: "Rare")).to eq([job])
    expect(matching(q: job.active_job_id)).to eq([job])
  end

  it "finds a job id that only appears in arguments" do
    id = SecureRandom.uuid
    job = create_job(args: [id])

    expect(matching(q: id)).to eq([job])
  end

  it "does not scan the table for a job id" do
    job = create_job

    expect(described_class.new(q: " #{job.active_job_id} ").scope.to_sql).not_to include("LIKE")
  end
end
