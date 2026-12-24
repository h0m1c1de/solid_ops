# frozen_string_literal: true

module SolidOps
  module JobsHelper
    STATE_TONES = {
      "ready" => "", "scheduled" => "", "queued" => "", "pending" => "",
      "running" => "active", "working" => "active", "enqueued" => "active",
      "blocked" => "warn", "paused" => "warn", "stale" => "warn",
      "finished" => "good", "completed" => "good", "alive" => "good",
      "failed" => "bad"
    }.freeze

    def state_tag(state)
      tag.span(state.to_s, class: ["state", STATE_TONES[state.to_s]].compact_blank)
    end

    # Reads preloaded executions, so call sites should preload JOB_EXECUTIONS.
    def job_state(job)
      return "finished" if job.finished?

      state = %w[failed claimed blocked scheduled ready].find { |name| job.public_send(:"#{name}_execution") } || "pending"
      state == "claimed" ? "running" : state
    end

    # Solid Queue serializes the error, but rows written by hand hold plain text.
    def job_error(job)
      error = job.failed_execution&.error
      error.is_a?(Hash) ? error.with_indifferent_access : { message: error.to_s }.with_indifferent_access
    end
  end
end
