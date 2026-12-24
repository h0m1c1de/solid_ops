# frozen_string_literal: true

module SolidOps
  # Reports state and progress of a job, readable with SolidOps.status(job_id).
  #
  #   class ImportJob < ApplicationJob
  #     include SolidOps::Trackable
  #
  #     def perform(rows)
  #       rows.each.with_index(1) { |row, i| progress.at(i, total: rows.size) }
  #     end
  #   end
  module Trackable
    extend ActiveSupport::Concern

    class Progress
      def initialize(job)
        @job = job
      end

      def at(progress, total: nil, message: nil)
        SolidOps::JobStatus.track(@job, **{ progress: progress, total: total, message: message&.truncate(255) }.compact)
      end
    end

    included do
      # Written before the enqueue, so a fast worker cannot be overwritten.
      before_enqueue { |job| SolidOps::JobStatus.track(job, state: "queued") }

      around_perform do |job, block|
        SolidOps::JobStatus.track(job, state: "working")
        block.call
        SolidOps::JobStatus.track(job, state: "completed")
      rescue Exception # rubocop:disable Lint/RescueException
        SolidOps::JobStatus.track(job, state: "failed")
        raise
      end
    end

    def progress
      @progress ||= Progress.new(self)
    end
  end
end
