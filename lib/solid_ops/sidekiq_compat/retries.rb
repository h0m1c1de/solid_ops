# frozen_string_literal: true

module SolidOps
  module SidekiqCompat
    # Retries that follow Sidekiq's rules: the count, the wait and what happens
    # when a job gives up.
    module Retries
      extend ActiveSupport::Concern

      # Sidekiq's own meaning of `retry: true`.
      DEFAULT_RETRIES = 25

      # Seconds to wait before a retry, following Sidekiq's documented backoff.
      RETRY_WAIT = lambda do |executions|
        count = executions - 1
        (count**4) + 15 + (rand(10) * (count + 1))
      end

      included do
        class_attribute :sidekiq_retries, instance_accessor: false, default: DEFAULT_RETRIES
        class_attribute :sidekiq_dead, instance_accessor: false, default: true
        # Sidekiq reads both from the instance.
        class_attribute :sidekiq_retry_in_block, instance_writer: false
        class_attribute :sidekiq_retries_exhausted_block, instance_writer: false
        attr_accessor :sidekiq_inline

        # Goes below inherited handlers for specific errors, so a discard_on in
        # ApplicationJob still counts, and above inherited ones for any error.
        catch_all = rescue_handlers.rindex { |name, _| %w[StandardError Exception].include?(name) }
        self.rescue_handlers = rescue_handlers.dup.insert(catch_all ? catch_all + 1 : 0, ["StandardError", :retry_like_sidekiq])
      end

      class_methods do
        # The block gets the retry count, the error and a Hash like Sidekiq's job
        # payload. It returns seconds, :discard, :kill or nil for the default wait.
        def sidekiq_retry_in(&block)
          self.sidekiq_retry_in_block = block
        end

        # The block gets a Hash like Sidekiq's job payload and the error.
        def sidekiq_retries_exhausted(&block)
          self.sidekiq_retries_exhausted_block = block
        end
      end

      private

      def retry_like_sidekiq(error)
        raise error if sidekiq_inline

        limit = self.class.sidekiq_retries
        return stop_retrying(error) unless limit
        return exhaust_retries(error) if executions > limit

        case wait = sidekiq_retry_wait(error)
        when :discard then stop_retrying(error, keep: false)
        when :kill then exhaust_retries(error)
        else retry_job(wait: wait, error: error)
        end
      end

      def sidekiq_retry_wait(error)
        count = executions - 1
        wait = guard_sidekiq_block { self.class.sidekiq_retry_in_block&.call(count, error, sidekiq_payload(error)) }
        return wait if %i[discard kill].include?(wait)

        seconds = wait.respond_to?(:to_i) ? wait.to_i : 0
        seconds.positive? ? seconds + rand(10 * (count + 1)) : RETRY_WAIT.call(executions)
      end

      def exhaust_retries(error)
        result = guard_sidekiq_block { self.class.sidekiq_retries_exhausted_block&.call(sidekiq_payload(error), error) }
        stop_retrying(error, keep: self.class.sidekiq_dead && result != :discard)
      end

      # Raising leaves a failed job behind, which is what Sidekiq calls dead.
      def stop_retrying(error, keep: true)
        ActiveSupport::Notifications.instrument("#{keep ? "retry_stopped" : "discard"}.active_job", job: self, error: error, adapter: queue_adapter)
        run_after_discard_procs(error)
        raise error if keep
      end

      # Sidekiq logs an error in these blocks and carries on.
      def guard_sidekiq_block
        yield
      rescue StandardError => e
        ActiveSupport.error_reporter.report(e, source: "solid_ops.sidekiq_compat")
        logger&.error("[SolidOps] #{self.class.name}: #{e.class} in a Sidekiq retry block: #{e.message}")
        nil
      end

      def sidekiq_payload(error)
        {
          "class" => self.class.name, "args" => arguments, "jid" => job_id, "queue" => queue_name,
          "retry" => self.class.sidekiq_retries, "retry_count" => executions - 1,
          "error_class" => error.class.name, "error_message" => error.message
        }
      end
    end
  end
end
