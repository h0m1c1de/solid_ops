# frozen_string_literal: true

module SolidOps
  # Picks the running jobs that have taken far longer than their class usually does,
  # judged by the runs that SolidOps recorded.
  class SlowJobs
    MINIMUM = 1.minute
    FACTOR = 3
    SAMPLE_SIZE = 200
    SAMPLES_NEEDED = 5
    MAX_CLASSES = 10

    SlowJob = Data.define(:job, :elapsed, :usual)

    # jobs need their claimed execution loaded.
    def initialize(jobs)
      @jobs = jobs.select { |job| self.class.elapsed(job) > MINIMUM }
    end

    # Seconds since a worker took the job.
    def self.elapsed(job)
      job.claimed_execution ? Time.current - job.claimed_execution.created_at : 0
    end

    # Longest first.
    def all
      @all ||= measured.select { |slow| slow.elapsed > slow.usual * FACTOR }.sort_by { |slow| -slow.elapsed }
    end

    def find(job)
      all.find { |slow| slow.job.id == job.id }
    end

    private

    def measured
      @jobs.group_by(&:class_name).first(MAX_CLASSES).flat_map do |class_name, jobs|
        usual = usual_seconds(class_name)
        usual ? jobs.map { |job| SlowJob.new(job: job, elapsed: self.class.elapsed(job), usual: usual) } : []
      end
    end

    # Median of the latest runs, or nil with too few of them.
    def usual_seconds(class_name)
      durations = Event.where(event_type: "job.perform", name: class_name).order(id: :desc).limit(SAMPLE_SIZE).pluck(:duration_ms).compact.sort
      durations[durations.size / 2] / 1000.0 if durations.size >= SAMPLES_NEEDED
    end
  end
end
