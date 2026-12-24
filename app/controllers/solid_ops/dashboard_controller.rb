# frozen_string_literal: true

module SolidOps
  class DashboardController < ApplicationController
    # Window name => [length, length of one chart slot].
    WINDOWS = {
      "5m" => [5.minutes, 10.seconds], "15m" => [15.minutes, 30.seconds], "30m" => [30.minutes, 1.minute],
      "1h" => [1.hour, 2.minutes], "6h" => [6.hours, 10.minutes], "24h" => [24.hours, 30.minutes], "7d" => [7.days, 6.hours]
    }.freeze

    def index
      @window = time_window
      base = SolidOps::Event.since(@window)

      @stats = base.group(:event_type)
                   .select("event_type, COUNT(*) as event_count, AVG(duration_ms) as avg_duration, MAX(duration_ms) as max_duration")
                   .index_by(&:event_type)

      performs = base.where(event_type: "job.perform")
      @runs = performs.timeline(from: @window, step: chart_step)
      @failures = performs.failed_performs.timeline(from: @window, step: chart_step)
      load_backlog if solid_queue_available?
    end

    def jobs
      @window = time_window
      base = SolidOps::Event.job_events.where("occurred_at >= ?", @window).limit(100_000)

      @enqueued = base.where(event_type: "job.enqueue")
      @performed = base.where(event_type: "job.perform")
      @enqueue_count = @enqueued.count
      @perform_count = @performed.count
      @avg_perform_ms = @performed.average(:duration_ms)
      @max_perform_ms = @performed.maximum(:duration_ms)
      @error_count = @performed.failed_performs.count
      @top_jobs = base.where(event_type: "job.perform")
                      .group(:name)
                      .select("name, COUNT(*) as event_count, AVG(duration_ms) as avg_duration")
                      .order("event_count DESC")
                      .limit(20)
      @recent = base.recent.limit(50)
    end

    def cache
      @window = time_window
      base = SolidOps::Event.cache_events.where("occurred_at >= ?", @window)

      @reads = base.where(event_type: "cache.read")
      @writes = base.where(event_type: "cache.write")
      @deletes = base.where(event_type: "cache.delete")
      @read_count = @reads.count
      @write_count = @writes.count
      @delete_count = @deletes.count
      @hit_count = @reads.cache_hits.count
      @miss_count = @read_count - @hit_count
      @hit_rate = @read_count.positive? ? (@hit_count.to_f / @read_count * 100).round(1) : nil
      @top_keys = base.group(:name)
                      .select("name, COUNT(*) as event_count")
                      .order("event_count DESC")
                      .limit(20)
      @recent = base.recent.limit(50)
    end

    def cable
      @window = time_window
      base = SolidOps::Event.cable_events.where("occurred_at >= ?", @window)

      @broadcast_count = base.count
      @avg_duration = base.average(:duration_ms)
      @streams = base.group(:name)
                     .select("name, COUNT(*) as event_count, AVG(duration_ms) as avg_duration")
                     .order("event_count DESC")
                     .limit(20)
      @recent = base.recent.limit(50)
    end

    private

    def load_backlog
      health = HealthCheck.new
      @health_failures = health.failures
      return if @health_failures.include?("database")

      @latency = health.latency
      @backlog = {
        "ready" => SolidQueue::ReadyExecution.count,
        "claimed" => SolidQueue::ClaimedExecution.count,
        "scheduled" => SolidQueue::ScheduledExecution.count,
        "blocked" => SolidQueue::BlockedExecution.count,
        "failed" => SolidQueue::FailedExecution.count
      }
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
