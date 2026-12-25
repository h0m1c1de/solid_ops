# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::DashboardController, type: :request do
  before do
    SolidOps.configure { |c| c.auth_check = nil }
  end

  describe "GET /solid_ops" do
    it "renders the dashboard" do
      get "/solid_ops"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Solid Ops")
    end
  end

  describe "GET /solid_ops/dashboard" do
    it "renders the dashboard index" do
      get "/solid_ops/dashboard"
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /solid_ops/dashboard/jobs" do
    before do
      SolidOps::Event.create!(
        event_type: "job.perform", name: "TestJob",
        duration_ms: 50, occurred_at: 10.minutes.ago, metadata: {}
      )
    end

    it "renders the jobs dashboard" do
      get "/solid_ops/dashboard/jobs"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("TestJob")
    end

    it "respects time window parameter" do
      get "/solid_ops/dashboard/jobs", params: { window: "5m" }
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /solid_ops/dashboard/cache" do
    before do
      SolidOps::Event.create!(
        event_type: "cache.read", name: "users/1",
        duration_ms: 1.5, occurred_at: 10.minutes.ago, metadata: { hit: true }
      )
      SolidOps::Event.create!(
        event_type: "cache.read", name: "users/2",
        duration_ms: 1.5, occurred_at: 10.minutes.ago, metadata: { hit: false }
      )
    end

    it "renders the cache dashboard with the hit rate" do
      get "/solid_ops/dashboard/cache"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("50.0%")
    end
  end

  describe "GET /solid_ops/dashboard/cache with no reads" do
    it "renders with nil hit_rate when there are no cache reads" do
      get "/solid_ops/dashboard/cache"
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /solid_ops/dashboard/cable" do
    before do
      SolidOps::Event.create!(
        event_type: "cable.broadcast", name: "chat",
        occurred_at: 5.minutes.ago, metadata: {}
      )
    end

    it "renders the cable dashboard" do
      get "/solid_ops/dashboard/cable"
      expect(response).to have_http_status(:ok)
    end
  end

  describe "activity totals" do
    def record(type, name, duration_ms, metadata = {})
      SolidOps::Event.create!(event_type: type, name: name, duration_ms: duration_ms, occurred_at: 5.minutes.ago, metadata: metadata)
    end

    def stats
      Nokogiri::HTML(response.body).css("dl.stats dt").to_h { |term| [term.text.strip, term.next_element.text.strip] }
    end

    it "counts jobs and their errors" do
      record("job.enqueue", "AJob", 1)
      record("job.perform", "AJob", 100)
      record("job.perform", "BJob", 300, { exception: "RuntimeError" })
      get "/solid_ops/dashboard/jobs"

      expect(stats).to include("Enqueued" => "1", "Run" => "2", "Raised an error" => "1", "Average run" => "200.0ms")
    end

    it "counts cache operations" do
      record("cache.read", "a", 1, { hit: true })
      record("cache.read", "a", 1, { hit: false })
      record("cache.write", "a", 1)
      get "/solid_ops/dashboard/cache"

      expect(stats).to include("Hit rate" => "50.0%", "Reads" => "2", "Misses" => "1", "Writes" => "1", "Deletes" => "0")
    end

    it "asks for the busiest names once" do
      record("cable.broadcast", "chat", 1)
      queries = []
      callback = ->(event) { queries << event.payload[:sql] }
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { get "/solid_ops/dashboard/cable" }

      expect(queries.grep(/GROUP BY .*name/).size).to eq(1)
    end
  end

  describe "time_window" do
    it "defaults to 1h" do
      get "/solid_ops/dashboard"
      expect(response).to have_http_status(:ok)
    end

    %w[5m 15m 30m 1h 6h 24h 7d].each do |window|
      it "accepts window=#{window}" do
        get "/solid_ops/dashboard", params: { window: window }
        expect(response).to have_http_status(:ok)
      end
    end

    it "falls back to 1h for unknown windows" do
      get "/solid_ops/dashboard", params: { window: "invalid" }
      expect(response).to have_http_status(:ok)
    end
  end
end
