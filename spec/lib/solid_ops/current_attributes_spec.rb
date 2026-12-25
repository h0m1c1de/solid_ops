# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Current attributes in jobs" do
  let(:seen) { [] }
  let(:adapter) { ActiveJob::QueueAdapters::TestAdapter.new }
  let!(:job_class) do
    log = seen
    stub_const("TenantJob", Class.new(ActiveJob::Base) do
      retry_on KeyError, wait: 0, attempts: 2

      define_method(:perform) do |fail_first = false|
        log << [ShopCurrent.shop, ShopCurrent.plan]
        raise KeyError if fail_first && executions == 1
      end
    end)
  end

  before do
    stub_const("ShopCurrent", Class.new(ActiveSupport::CurrentAttributes) { attribute :shop, :plan })
    SolidOps.configuration.current_attributes = ["ShopCurrent"]
    job_class.queue_adapter = adapter
  end

  after { ShopCurrent.reset }

  def run_last_job
    ShopCurrent.reset
    ActiveJob::Base.execute(adapter.enqueued_jobs.last.except(:job, :args, :queue, :priority, :at))
  end

  it "gives a job the values of its enqueue and resets them afterwards" do
    ShopCurrent.set(shop: "north", plan: :gold) { job_class.perform_later }
    run_last_job

    expect(seen).to eq([["north", :gold]])
    expect(ShopCurrent.shop).to be_nil
  end

  it "keeps the values and the correlation id for a retry" do
    ShopCurrent.set(shop: "north") { job_class.perform_later(true) }
    run_last_job
    run_last_job

    expect(seen).to eq([["north", nil]] * 2)
    expect(adapter.enqueued_jobs.map { |job| job["solid_ops_meta"]["correlation_id"] }.uniq.size).to eq(1)
  end

  it "stores a record as a reference" do
    event = SolidOps::Event.create!(event_type: "job.perform", name: "x", occurred_at: Time.current)
    ShopCurrent.set(shop: event) { job_class.perform_later }

    expect(adapter.enqueued_jobs.last["solid_ops_current"].to_json).to include("_aj_globalid")
    run_last_job
    expect(seen).to eq([[event, nil]])
  end

  it "adds nothing to the job when no class is configured" do
    SolidOps.configuration.current_attributes = []
    ShopCurrent.set(shop: "north") { job_class.perform_later }

    expect(adapter.enqueued_jobs.last).not_to have_key("solid_ops_current")
  end
end
