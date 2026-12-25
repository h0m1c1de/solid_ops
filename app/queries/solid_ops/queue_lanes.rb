# frozen_string_literal: true

module SolidOps
  # What each queue is doing right now, with a fixed number of grouped queries.
  class QueueLanes
    RATE_WINDOW = 5.minutes
    RUNNING_LIMIT = 500
    RUNNING_COLUMNS = %w[id queue_name class_name active_job_id].freeze

    Lane = Data.define(:name, :paused, :ready, :oldest_at, :running, :scheduled, :failed, :per_minute) do
      def wait
        oldest_at && (Time.current - oldest_at)
      end

      def stopped?
        paused && ready.positive?
      end
    end

    def lanes
      @lanes ||= names.map do |name|
        Lane.new(name: name, paused: paused.include?(name), ready: ready.fetch(name, 0), oldest_at: oldest[name],
                 running: running_by_queue.fetch(name, []), scheduled: scheduled.fetch(name, 0), failed: failed.fetch(name, 0),
                 per_minute: (finished.fetch(name, 0) / (RATE_WINDOW / 1.minute)).round)
      end
    end

    # Running jobs, longest first.
    def running
      @running ||= SolidQueue::Job.joins(:claimed_execution).preload(:claimed_execution)
                                  .select(RUNNING_COLUMNS.map { |column| "solid_queue_jobs.#{column}" })
                                  .order("solid_queue_claimed_executions.created_at").limit(RUNNING_LIMIT).to_a
    end

    # Running jobs that have taken far longer than usual, as SlowJobs::SlowJob.
    def slow
      @slow ||= SlowJobs.new(running).all
    end

    def slow?(job)
      slow.any? { |entry| entry.job.id == job.id }
    end

    def total(attribute)
      lanes.sum { |lane| lane.public_send(attribute) }
    end

    # False when finished jobs are deleted at once, so nobody can count them.
    def rates?
      SolidQueue.preserve_finished_jobs
    end

    private

    # A paused queue can be empty of jobs and still matter.
    def names
      (QueueNames.all | paused).sort
    end

    def paused
      @paused ||= SolidQueue::Pause.pluck(:queue_name)
    end

    def ready
      @ready ||= SolidQueue::ReadyExecution.group(:queue_name).count
    end

    def oldest
      @oldest ||= SolidQueue::ReadyExecution.group(:queue_name).minimum(:created_at)
    end

    def scheduled
      @scheduled ||= SolidQueue::ScheduledExecution.group(:queue_name).count
    end

    def failed
      @failed ||= SolidQueue::FailedExecution.joins(:job).group("solid_queue_jobs.queue_name").count
    end

    def finished
      @finished ||= rates? ? SolidQueue::Job.where(finished_at: RATE_WINDOW.ago..).group(:queue_name).count : {}
    end

    def running_by_queue
      @running_by_queue ||= running.group_by(&:queue_name)
    end
  end
end
