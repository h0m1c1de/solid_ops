# frozen_string_literal: true

module SolidOps
  class DashboardController < ApplicationController
    # Window name => [length, length of one chart slot].
    WINDOWS = {
      "5m" => [5.minutes, 10.seconds], "15m" => [15.minutes, 30.seconds], "30m" => [30.minutes, 1.minute],
      "1h" => [1.hour, 2.minutes], "6h" => [6.hours, 10.minutes], "24h" => [24.hours, 30.minutes], "7d" => [7.days, 6.hours]
    }.freeze

    # The script asks again every few seconds for what is happening now. History
    # comes from the events table, which can be large, so it loads with the page.
    def index
      load_queues if solid_queue_available?
      load_history unless live_request?
    end

    def jobs
      @window = time_window
      base = SolidOps::Event.job_events.since(@window)
      performed = base.where(event_type: "job.perform")
      totals = base.totals_by_type

      @enqueue_count = totals["job.enqueue"]&.event_count.to_i
      @perform_count = totals["job.perform"]&.event_count.to_i
      @avg_perform_ms = totals["job.perform"]&.avg_duration
      @max_perform_ms = totals["job.perform"]&.max_duration
      @error_count = performed.failed_performs.count
      @top_jobs = performed.busiest
      @recent = base.recent.limit(50).to_a
    end

    def cache
      @window = time_window
      base = SolidOps::Event.cache_events.since(@window)
      totals = base.totals_by_type

      @read_count = totals["cache.read"]&.event_count.to_i
      @write_count = totals["cache.write"]&.event_count.to_i
      @delete_count = totals["cache.delete"]&.event_count.to_i
      @hit_count = base.cache_hits.count
      @miss_count = @read_count - @hit_count
      @hit_rate = @read_count.positive? ? (@hit_count.to_f / @read_count * 100).round(1) : nil
      @top_keys = base.busiest
      @recent = base.recent.limit(50).to_a
    end

    def cable
      @window = time_window
      base = SolidOps::Event.cable_events.since(@window)
      totals = base.totals_by_type["cable.broadcast"]

      @broadcast_count = totals&.event_count.to_i
      @avg_duration = totals&.avg_duration
      @streams = base.busiest
      @recent = base.recent.limit(50).to_a
    end

    private

    def load_queues
      health = HealthCheck.new.failures
      return @database_down = true if health.include?("database")

      @lanes = QueueLanes.new
      @threads = SolidQueue::Process.where(kind: "Worker").sum { |worker| helpers.worker_threads(worker) }
      @attention = Attention.new(helpers, lanes: @lanes, health_failures: health, expected: expected_jobs)
    end

    def load_history
      @window = time_window
      events = SolidOps::Event.since(@window)
      performs = events.where(event_type: "job.perform")

      @stats = events.totals_by_type
      @hits = events.cache_hits.count if @stats["cache.read"]
      @runs = performs.timeline(from: @window, step: chart_step)
      @failures = performs.failed_performs.timeline(from: @window, step: chart_step)
    end

    def expected_jobs
      (session[:solid_ops_expected] || {}).filter_map { |id, ends_at| id.to_i if ends_at > Time.current.to_i }
    end

    def time_window
      selected_window.first.ago
    end

    def chart_step
      selected_window.last
    end

    def selected_window
      WINDOWS.fetch(params[:window].to_s, WINDOWS["1h"])
    end
  end
end
