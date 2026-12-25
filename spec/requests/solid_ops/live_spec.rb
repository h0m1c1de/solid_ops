# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Live pages", type: :request do
  def page
    Nokogiri::HTML(response.body)
  end

  before { create_job(state: "failed") }

  it "have regions with their own ids, which the script can replace" do
    %w[/ /jobs /jobs/errors /queues /processes /batches /recurring-tasks].each do |path|
      get "/solid_ops#{path}"
      ids = page.css("[data-live]").map { |region| region["id"] }

      expect(ids).to include("nav").and all(be_present)
      expect(ids.uniq).to eq(ids)
      expect(ids.size).to be > 1
    end
  end

  it "leave out history when only the live parts are wanted" do
    queries = []
    ActiveSupport::Notifications.subscribed(->(event) { queries << event.payload[:sql] }, "sql.active_record") do
      get "/solid_ops", headers: { "X-SolidOps-Live" => "1" }
    end

    expect(response).to have_http_status(:ok)
    expect(queries.grep(/solid_ops_events/)).to be_empty
  end

  it "tell the script how often to ask" do
    get "/solid_ops"
    expect(page.at_css("body")["data-live-seconds"]).to eq("5")

    SolidOps.configuration.live_interval = nil
    get "/solid_ops"
    expect(page.at_css("body")["data-live-seconds"]).to be_blank
  end

  it "work under a strict content security policy" do
    %w[/ /jobs /jobs/errors /queues].each do |path|
      get "/solid_ops#{path}"
      expect(page.css("[style], style, script:not([src])")).to be_empty
    end
  end

  it "start in the remembered theme, and ignore any other value" do
    cookies[:solid_ops_theme] = "dark"
    get "/solid_ops"
    expect(page.at_css("html")["data-theme"]).to eq("dark")

    cookies[:solid_ops_theme] = "x"
    get "/solid_ops"
    expect(page.at_css("html")["data-theme"]).to be_nil
  end

  it "show the number of failed jobs in the navigation" do
    get "/solid_ops/queues"
    expect(page.at_css(".side a[href$='/jobs/errors'] .count").text).to eq("1")
  end
end
