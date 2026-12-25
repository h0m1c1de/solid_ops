# frozen_string_literal: true

require "digest"

module SolidOps
  # Groups current failures by exception class and message. Quoted values and
  # words with a digit, such as ids, are masked first, so one bug is one group.
  class ErrorGroups
    SAMPLE_SIZE = 5_000

    Group = Data.define(:fingerprint, :exception_class, :message, :backtrace, :failures, :failed_at, :sample_job_id, :job_classes, :queues) do
      def first_failed_at
        failed_at.min
      end

      def last_failed_at
        failed_at.max
      end

      # Failures in equal slots of time from the first one until now, as [time, count].
      def timeline(slots: 48)
        first = first_failed_at
        step = [(Time.current - first) / slots, 1].max
        counts = failed_at.map { |time| ((time - first) / step).floor.clamp(0, slots - 1) }.tally
        Array.new(slots) { |slot| [first + (slot * step), counts.fetch(slot, 0)] }
      end
    end

    # since: leaves out older failures among the newest that limit: lets in.
    def initialize(since: nil, limit: SAMPLE_SIZE)
      @since = since
      @limit = limit
    end

    # Solid Queue serializes the error, but rows written by hand hold plain text.
    def self.error_of(execution)
      error = execution&.error
      (error.is_a?(Hash) ? error : { message: error.to_s }).with_indifferent_access
    end

    def self.fingerprint(execution)
      error = error_of(execution)
      pattern = error[:message].to_s
                               .gsub(/\b(?:0x)?\h{8,}(?:-\h{4,})*\b/, "ID")
                               .gsub(/"[^"]*"|'[^']*'/, "VALUE")
                               .gsub(/\b[a-z]+_\h{6,}\b/, "ID")
                               .gsub(/\w*\d\w*/, "ID")

      Digest::SHA256.hexdigest("#{error[:exception_class]}|#{pattern}").first(16)
    end

    # Newest failures only, to bound memory. sampled? tells the page to say so.
    def groups
      @groups ||= executions.group_by { |execution| self.class.fingerprint(execution) }
                            .map { |fingerprint, members| build_group(fingerprint, members) }
                            .sort_by { |group| [-group.failures, group.exception_class.to_s] }
    end

    def sampled?
      executions.size == @limit
    end

    def find(fingerprint)
      groups.find { |group| group.fingerprint == fingerprint }
    end

    def job_ids_for(fingerprint)
      executions.select { |execution| self.class.fingerprint(execution) == fingerprint }.map(&:job_id)
    end

    private

    def executions
      @executions ||= SolidQueue::FailedExecution.includes(:job).order(id: :desc).limit(@limit).to_a
                                                 .select { |execution| @since.nil? || execution.created_at >= @since }
    end

    def build_group(fingerprint, members)
      newest = members.first
      error = self.class.error_of(newest)
      Group.new(
        fingerprint: fingerprint,
        exception_class: error[:exception_class].presence || "Unknown error",
        message: error[:message],
        backtrace: error[:backtrace],
        failures: members.size,
        failed_at: members.map(&:created_at),
        sample_job_id: newest.job_id,
        job_classes: members.filter_map { |execution| execution.job&.class_name }.uniq.sort,
        queues: members.filter_map { |execution| execution.job&.queue_name }.uniq.sort
      )
    end
  end
end
