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

    def job_error(job)
      ErrorGroups.error_of(job.failed_execution)
    end

    # The mailer and its method instead of the job class that all mailers share.
    def job_title(job)
      return job.class_name unless job.class_name == "ActionMailer::MailDeliveryJob"

      mailer, action = Array(job.arguments["arguments"]).first(2)
      mailer.is_a?(String) && action.is_a?(String) ? "#{mailer}##{action}" : job.class_name
    end

    # How long the job has been in its state. Reads preloaded executions, as job_state does.
    def job_timing(job)
      case job_state(job)
      when "finished" then time_ago_short(job.finished_at)
      when "failed" then time_ago_short(job.failed_execution.created_at)
      when "running" then "for #{duration_since(job.claimed_execution.created_at)}"
      when "scheduled" then due_in(job.scheduled_execution.scheduled_at)
      when "ready" then "for #{duration_since(job.ready_execution.created_at)}"
      else time_ago_short(job.created_at)
      end
    end

    # Solid Queue renamed the setting in 1.7.
    def worker_threads(process)
      settings = (process.metadata || {}).to_h.with_indifferent_access
      (settings[:pool_size] || settings[:thread_pool_size]).to_i
    end

    def due_in(time)
      time.future? ? "in #{brief_duration(time - Time.current)}" : "due now"
    end

    # The arguments on one line, or nil when the job class keeps them out of logs.
    def arguments_preview(job)
      job_class = job.class_name.safe_constantize
      return if job_class.respond_to?(:log_arguments?) && !job_class.log_arguments?

      arguments = job.arguments.is_a?(Hash) ? job.arguments["arguments"] : job.arguments
      Array(arguments).map { |argument| readable_argument(argument).to_json }.join(", ").truncate(160).presence
    end

    # What happened to a job, oldest first, as [mark, title, detail, time].
    def job_history(job, failures)
      attempts = failures.map { |failure| ["bad", "Attempt #{failure.attempt} failed", failure.exception_class, failure.failed_at] }
      attempts << ["bad", "Failed", job_error(job)[:exception_class], job.failed_execution.created_at] if job.failed? && attempts.empty?
      [["", "Enqueued", "On #{job.queue_name}", job.created_at], *attempts].sort_by(&:last) + [current_step(job)].compact
    end

    # A heading and a sentence on the job that was retried first.
    def trial_report(trial)
      case trial.outcome
      when "running" then ["Trying one job", "Job #{trial.id} is #{job_state(trial.job) == "running" ? "running" : "in line"} now."]
      when "finished" then ["It worked", "Job #{trial.id} finished. The rest should be safe to retry."]
      when "retrying" then ["It raised again", "Job #{trial.id} has attempts left and will try again by itself."]
      else ["Still broken", "Job #{trial.id} failed again."]
      end
    end

    private

    def current_step(job)
      case job_state(job)
      when "running" then ["active", "Running now", "For #{duration_since(job.claimed_execution.created_at)}", job.claimed_execution.created_at]
      when "scheduled" then ["", "Scheduled", "Runs #{due_in(job.scheduled_execution.scheduled_at)}", job.scheduled_execution.scheduled_at]
      when "blocked" then ["warn", "Blocked", "Another job holds #{job.concurrency_key}", job.blocked_execution.created_at]
      when "ready" then ["", "Waiting for a free worker", "For #{duration_since(job.ready_execution.created_at)}", job.ready_execution.created_at]
      when "finished" then ["good", "Finished", nil, job.finished_at]
      end
    end

    # Active Job wraps records and hashes in keys of its own.
    def readable_argument(argument)
      case argument
      when Hash
        return argument["_aj_globalid"].split("/").last(2).join(" ") if argument.key?("_aj_globalid")

        argument.reject { |key, _| key.to_s.start_with?("_aj_") }.transform_values { |value| readable_argument(value) }
      when Array then argument.map { |value| readable_argument(value) }
      else argument
      end
    end
  end
end
