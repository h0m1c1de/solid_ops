# frozen_string_literal: true

module SolidOps
  # The list that opens the overview: what a person should look at, worst first.
  class Attention
    RECENT = 1.hour
    SAMPLE_SIZE = 1_000
    PER_KIND = 3
    TONES = %w[bad run hold].freeze

    # tone: bad (something failed), run (a job in progress) or hold (jobs that wait).
    # verb: :get draws a link, anything else a button that sends the params.
    Item = Data.define(:tone, :figure, :title, :detail, :label, :path, :verb, :params) do
      def initialize(detail: nil, verb: :get, params: {}, **)
        super
      end

      def change?
        verb != :get
      end
    end

    # expected: ids of running jobs that somebody has marked as fine.
    def initialize(view, lanes:, health_failures: [], expected: [])
      @view = view
      @lanes = lanes
      @health_failures = health_failures
      @expected = expected
    end

    def items
      @items ||= [*health, *errors, *extensions, *slow, *paused].sort_by.with_index { |item, index| [TONES.index(item.tone) || TONES.size, index] }
    end

    private

    def health
      process = { label: "See the workers", path: urls.processes_path, tone: "bad" }
      [
        (if @health_failures.include?("worker")
           Item.new(figure: "Off", title: "No worker is running", detail: "Jobs are not being processed",
                    **process)
         end),
        if @health_failures.include?("dispatcher")
          Item.new(figure: "Off", title: "No dispatcher is running", detail: "Scheduled jobs will not start", **process)
        end,
        (late if @health_failures.include?("latency"))
      ].compact
    end

    def late
      lane = @lanes.lanes.reject(&:paused).select(&:oldest_at).min_by(&:oldest_at)
      return unless lane

      Item.new(tone: "bad", figure: @view.brief_duration(lane.wait), title: "Jobs on #{lane.name} wait longer than your limit",
               detail: "#{@view.number_with_delimiter(lane.ready)} in line", label: "See them",
               path: urls.jobs_path(state: "ready", queue: lane.name))
    end

    def errors
      ErrorGroups.new(since: RECENT.ago, limit: SAMPLE_SIZE).groups.first(PER_KIND).map do |group|
        Item.new(tone: "bad", figure: @view.number_with_delimiter(group.failures),
                 title: "#{group.job_classes.first} failed with #{group.exception_class}",
                 detail: "In the last hour, most recently #{@view.time_ago_short(group.last_failed_at)}",
                 label: "See the cause", path: urls.errors_jobs_path(group: group.fingerprint))
      end
    end

    def slow
      @lanes.slow.reject { |slow| @expected.include?(slow.job.id) }.first(PER_KIND).map do |slow|
        Item.new(tone: "run", figure: @view.brief_duration(slow.elapsed), title: "#{slow.job.class_name} is running far longer than usual",
                 detail: "It usually takes #{@view.format_duration(slow.usual * 1000)}", label: "Look inside",
                 path: urls.jobs_path(state: "claimed", job: slow.job.id))
      end
    end

    def paused
      @lanes.lanes.select(&:stopped?).first(PER_KIND).map do |lane|
        Item.new(tone: "hold", figure: @view.number_with_delimiter(lane.ready), title: "The #{lane.name} queue is paused with jobs waiting",
                 detail: "The oldest has waited #{@view.brief_duration(lane.wait)}", label: "Resume",
                 path: urls.resume_queue_path(lane.name), verb: :post)
      end
    end

    def extensions
      SolidOps.extensions.attention_items(@view).map { |item| Item.new(**item) }
    end

    def urls
      @view.solid_ops
    end
  end
end
