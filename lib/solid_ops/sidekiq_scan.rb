# frozen_string_literal: true

require "pathname"

module SolidOps
  # Reads an application's source, without loading it, and lists what a move
  # from Sidekiq to Solid Queue has to change.
  class SidekiqScan
    Rule = Struct.new(:level, :pattern, :advice, keyword_init: true)
    Finding = Struct.new(:path, :line, :level, :source, :advice, keyword_init: true)

    LEVELS = {
      ready: "Works after a small edit",
      change: "Needs a code change",
      manual: "Needs a decision"
    }.freeze

    JOB_CLASS = /include\s+(?:::)?Sidekiq::(?:Job|Worker)\b/

    RULES = [
      Rule.new(level: :ready, pattern: JOB_CLASS,
               advice: "Inherit from ApplicationJob and include SolidOps::SidekiqCompat"),
      Rule.new(level: :ready, pattern: /sidekiq_retries_exhausted|sidekiq_retry_in/,
               advice: "Works through SolidOps::SidekiqCompat"),
      Rule.new(level: :change, pattern: /sidekiq_options.*\b(?:lock|unique|unique_for|unique_until|on_conflict)\b/,
               advice: "Include SolidOps::Unique and call unique_for"),
      Rule.new(level: :manual, pattern: /sidekiq_options.*\b(?:expires_in|encrypt|tags|pool|retry_for|client_class)\b/,
               advice: "This option has no direct equivalent; remove it or replace the behavior"),
      Rule.new(level: :ready, pattern: /^\s*sidekiq_options\b/,
               advice: "queue, retry, dead and backtrace work through SolidOps::SidekiqCompat"),
      Rule.new(level: :change, pattern: /Sidekiq::Batch\b/,
               advice: "Use SolidQueue::Batch.enqueue with on_finish, on_success or on_failure"),
      Rule.new(level: :manual, pattern: /Sidekiq::Limiter\b|sidekiq_throttle\b|Sidekiq::Throttled/,
               advice: "Use limits_concurrency for concurrency; rate limits need another tool"),
      Rule.new(level: :change, pattern: /Sidekiq::IterableJob\b/,
               advice: "Use ActiveJob::Continuable (Rails 8.1 or later)"),
      Rule.new(level: :change, pattern: /Sidekiq::Status\.configure_|SidekiqUniqueJobs\b|require\s+["']sidekiq-/,
               advice: "Remove together with the gem"),
      Rule.new(level: :change, pattern: /Sidekiq::Status\b/,
               advice: "Include SolidOps::Trackable and call progress.at"),
      Rule.new(level: :change, pattern: /Sidekiq::(?:Cron|Scheduler|Periodic)|\.periodic\b/,
               advice: "Move schedules to config/recurring.yml"),
      Rule.new(level: :change, pattern: %r{Sidekiq::CurrentAttributes\b|sidekiq/middleware/current_attributes},
               advice: "Set config.current_attributes in config/initializers/solid_ops.rb"),
      Rule.new(level: :manual, pattern: /(?:client|server)_middleware|Sidekiq::(?:Client|Server)Middleware\b/,
               advice: "Rewrite as Active Job callbacks: around_perform for server, around_enqueue for client"),
      Rule.new(level: :manual, pattern: /death_handlers/,
               advice: "Call after_discard in ApplicationJob"),
      Rule.new(level: :change, pattern: /transactional_push!/,
               advice: "Set enqueue_after_transaction_commit = true in ApplicationJob (Rails 7.2 or later)"),
      Rule.new(level: :manual, pattern: /Sidekiq\.redis|Sidekiq::(?:Queue|RetrySet|ScheduledSet|DeadSet|Stats|ProcessSet|Workers|WorkSet)\b/,
               advice: "Query the SolidQueue models instead of Redis"),
      Rule.new(level: :change, pattern: /Sidekiq::Client\.push/,
               advice: "Call perform_later, or perform_bulk for many jobs"),
      Rule.new(level: :change, pattern: %r{Sidekiq::Web\b|sidekiq/(?:\w+/)?web},
               advice: "Mount SolidOps::Engine"),
      Rule.new(level: :change, pattern: %r{Sidekiq::Testing\b|Sidekiq\.testing!|sidekiq/testing},
               advice: "Use ActiveJob::TestHelper"),
      Rule.new(level: :change, pattern: /Sidekiq::(?:Job|Worker)\.(?:clear_all|drain_all|jobs)\b|(?:Job|Worker)\.(?:jobs|drain|clear|perform_one)\b/,
               advice: "Use enqueued_jobs and perform_enqueued_jobs from ActiveJob::TestHelper"),
      Rule.new(level: :change, pattern: /have_enqueued_sidekiq_job|enqueue_sidekiq_job/,
               advice: "Use have_enqueued_job or have_been_enqueued from rspec-rails"),
      Rule.new(level: :change, pattern: %r{\bexec\s+sidekiq\b|bin/sidekiq\b|^\w+:\s*sidekiq\b},
               advice: "Run bin/jobs next to it, and instead of it once Redis is empty"),
      Rule.new(level: :change, pattern: /queue_adapter\s*=\s*:sidekiq/,
               advice: "Set the adapter to :solid_queue"),
      Rule.new(level: :change, pattern: /^\s*gem\s+["']sidekiq/,
               advice: "Remove when every job has moved"),
      Rule.new(level: :change, pattern: /Sidekiq\.configure_(?:server|client)/,
               advice: "Remove when every job has moved; move startup and shutdown hooks to SolidQueue.on_start and on_stop"),
      # Last, so that nothing goes unmentioned.
      Rule.new(level: :manual, pattern: /\bSidekiq(?!Compat)|require\s+["']sidekiq/,
               advice: "No rule for this use of Sidekiq; check it by hand")
    ].freeze

    FILES = %w[
      Gemfile Procfile* Dockerfile* compose*.yml docker-compose*.yml bin/* config/deploy*.yml
      app/**/*.rb lib/**/*.{rb,rake} config/**/*.rb spec/**/*.rb test/**/*.rb
    ].freeze
    CONFIG_FILES = {
      "config/sidekiq.yml" => "Move queues and concurrency to config/queue.yml",
      "config/schedule.yml" => "Move schedules to config/recurring.yml"
    }.freeze

    def initialize(root)
      @root = Pathname(root)
    end

    def findings
      @findings ||= without_settled(source_findings + config_findings)
    end

    def report
      return "Nothing left to change for a move from Sidekiq." if findings.empty?

      sections = LEVELS.filter_map do |level, title|
        matches = findings.select { |finding| finding.level == level }
        next if matches.empty?

        rows = matches.map { |f| "  #{f.path}:#{f.line}  #{f.source}\n    #{f.advice}" }
        ["#{title} (#{matches.size})", *rows].join("\n")
      end

      [*sections, NOTES].join("\n\n")
    end

    NOTES = <<~TEXT.chomp
      Check by hand
        Arguments: perform_later keeps symbols and hash keys as they were; Sidekiq and perform_async turn them into strings.
        Jobs already in Redis stay there. Run both systems until the Sidekiq queues and retries are empty.
        Solid Queue polls a database. Load test first if you run thousands of jobs a second.
    TEXT

    private

    # Options need no attention once every class has moved to SidekiqCompat.
    def without_settled(found)
      found.any? { |finding| finding.source.match?(JOB_CLASS) } ? found : found.reject { |finding| finding.level == :ready }
    end

    def source_findings
      FILES.flat_map { |glob| @root.glob(glob) }.select(&:file?).uniq.sort.flat_map { |path| scan(path) }
    end

    def scan(path)
      path.each_line.with_index(1).filter_map do |line, number|
        line = line.scrub
        next if line.lstrip.start_with?("#")

        rule = RULES.find { |candidate| candidate.pattern.match?(line) }
        build(path.relative_path_from(@root).to_s, number, rule.level, line.strip, rule.advice) if rule
      end
    end

    def config_findings
      CONFIG_FILES.filter_map do |path, advice|
        build(path, 1, :change, "file exists", advice) if @root.join(path).file?
      end
    end

    def build(path, line, level, source, advice)
      Finding.new(path: path, line: line, level: level, source: source, advice: advice)
    end
  end
end
