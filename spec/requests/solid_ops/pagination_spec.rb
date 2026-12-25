# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Pagination", type: :request do
  let(:controller) do
    SolidOps::ApplicationController.new.tap { |built| built.params = ActionController::Parameters.new }
  end

  it "counts rows whose selected columns are empty" do
    create_job
    scope = SolidQueue::Job.select(:id, :class_name, :finished_at)

    expect(controller.send(:paginate, scope).map(&:class_name)).to eq(["TestJob"])
    expect(controller.instance_variable_get(:@total_count)).to eq(1)
  end

  it "asks for the rows of a page only once" do
    create_job
    page = controller.send(:paginate, SolidQueue::Job.all)

    expect(page).to be_loaded
  end
end
