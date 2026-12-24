# frozen_string_literal: true

require "digest"

module SolidOps
  # Groups current failures by exception class and message. Numbers, hex ids and
  # quoted values are masked first, so one bug is one group.
  class ErrorGroups
    SAMPLE_SIZE = 5_000

    Group = Data.define(:fingerprint, :exception_class, :message, :failures, :last_failed_at, :sample_job_id, :job_classes)

    def self.fingerprint(execution)
      pattern = execution.message.to_s
                         .gsub(/\b(?:0x)?\h{8,}(?:-\h{4,})*\b/, "ID")
                         .gsub(/"[^"]*"|'[^']*'/, "VALUE")
                         .gsub(/\d+/, "N")

      Digest::SHA256.hexdigest("#{execution.exception_class}|#{pattern}").first(16)
    end

    # Newest failures only, to bound memory. sampled? tells the page to say so.
    def groups
      executions.group_by { |execution| self.class.fingerprint(execution) }
                .map { |fingerprint, members| build_group(fingerprint, members) }
                .sort_by { |group| [-group.failures, group.exception_class.to_s] }
    end

    def sampled?
      executions.size == SAMPLE_SIZE
    end

    def job_ids_for(fingerprint)
      executions.select { |execution| self.class.fingerprint(execution) == fingerprint }.map(&:job_id)
    end

    private

    def executions
      @executions ||= SolidQueue::FailedExecution.includes(:job).order(id: :desc).limit(SAMPLE_SIZE).to_a
    end

    def build_group(fingerprint, members)
      newest = members.first
      Group.new(
        fingerprint: fingerprint,
        exception_class: newest.exception_class,
        message: newest.message,
        failures: members.size,
        last_failed_at: newest.created_at,
        sample_job_id: newest.job_id,
        job_classes: members.filter_map { |execution| execution.job&.class_name }.uniq.sort
      )
    end
  end
end
