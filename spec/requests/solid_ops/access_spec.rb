# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Access and extensions", type: :request do
  context "with no auth_check outside development and test" do
    before { allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new("production")) }

    it "stays closed and says why" do
      get "/solid_ops"

      expect(response).to have_http_status(:unauthorized)
      expect(response.body).to include("auth_check")
    end

    it "opens when the application says its route is protected" do
      SolidOps.configuration.allow_unauthenticated = true
      get "/solid_ops"

      expect(response).to have_http_status(:ok)
    end
  end

  it "lets an extension refuse changes but not reading" do
    SolidOps.extensions.authorize { |controller| controller.request.get? }
    job = create_job(state: "failed")

    post "/solid_ops/jobs/#{job.id}/retry"
    expect(response).to have_http_status(:forbidden)

    get "/solid_ops/jobs/#{job.id}"
    expect(response).to have_http_status(:ok)
  end

  it "shows the navigation items and panels of an extension" do
    SolidOps.extensions.nav_item(label: "Limits", path: ->(view) { "#{view.solid_ops.root_path}limits" })
    SolidOps.extensions.dashboard_panel("solid_ops/shared/time_window")
    get "/solid_ops"
    page = Nokogiri::HTML(response.body)

    expect(page.at_css("nav.side a[href='/solid_ops/limits']").text).to eq("Limits")
    expect(page.css("nav.window").size).to eq(2)
  end

  describe "dashboard files" do
    it "are served with a version that the layout links to" do
      get "/solid_ops"
      path = Nokogiri::HTML(response.body).at_css("link[rel=stylesheet]")["href"]
      get path

      expect(response.media_type).to eq("text/css")
      expect(response.headers["Cache-Control"]).to include("max-age=31556952")
    end

    it "do not include anything else" do
      get "/solid_ops/assets/engine.rb"
      expect(response).to have_http_status(:not_found)
    end
  end
end
