# frozen_string_literal: true

module SolidOps
  class JobsController < ApplicationController
    before_action :require_solid_queue!

    MORE_REMAIN = " More remain, so run it again."

    def index
      @query = JobQuery.new(params)
      @jobs = paginate(@query.scope.includes(*JOB_EXECUTIONS).order(id: :desc))
      @queue_names = SolidQueue::Queue.all.map(&:name).sort
    end

    def show
      @job = SolidQueue::Job.find(params[:id])
      @failures = job_tables_available? ? JobFailure.for_job(@job.active_job_id).recent.limit(25) : []
      @status = SolidOps.status(@job.active_job_id) if job_tables_available?
    end

    def running
      base = SolidQueue::Job
             .joins(:claimed_execution)
             .includes(:claimed_execution)
             .order("solid_queue_claimed_executions.created_at ASC")
      @running_count = base.count
      @running_jobs  = base.limit(500)
    end

    def failed
      scope = SolidQueue::Job
              .joins(:failed_execution)
              .includes(:failed_execution)
              .order("solid_queue_failed_executions.id DESC")
      @failed_jobs = paginate(scope)
    end

    def errors
      @error_groups = ErrorGroups.new
      @groups = @error_groups.groups
    end

    # Applies to a fingerprint from the errors page, or to the current filters.
    def bulk
      operation = params[:operation].to_s
      scope = bulk_scope
      return head(:bad_request) unless BulkJobAction::OPERATIONS.include?(operation) && scope

      redirect_back fallback_location: jobs_path, notice: change_jobs(scope, operation, "jobs")
    end

    def retry
      job = SolidQueue::Job.find(params[:id])
      job.retry
      redirect_back fallback_location: failed_jobs_path, notice: "Job #{job.id} queued for retry."
    end

    def discard
      job = SolidQueue::Job.find(params[:id])
      return refuse_running(job) if job.claimed?

      SolidOps::BulkJobAction.new(SolidQueue::Job.where(id: job.id), "discard").call
      redirect_to failed_jobs_path, notice: "Job #{job.id} discarded."
    end

    def retry_all
      redirect_to failed_jobs_path, notice: change_jobs(JobQuery.new(state: "failed").scope, "retry", "failed jobs")
    end

    def discard_all
      redirect_to failed_jobs_path, notice: change_jobs(JobQuery.new(state: "failed").scope, "discard", "failed jobs")
    end

    def clear_finished
      count = BatchDelete.call(SolidQueue::Job.clearable, time_limit: BulkJobAction::TIME_LIMIT)
      more = MORE_REMAIN if SolidQueue::Job.clearable.exists?
      redirect_to queues_path, notice: "#{count} finished jobs cleared.#{more}"
    end

    def destroy
      job = SolidQueue::Job.find(params[:id])
      return refuse_running(job) if job.claimed?

      job.destroy
      redirect_to queues_path, notice: "Job #{params[:id]} deleted."
    end

    private

    # Runs the change and describes it.
    def change_jobs(scope, operation, label)
      action = BulkJobAction.new(scope, operation)
      count = action.call
      "#{count} #{label} #{operation == "retry" ? "queued for retry" : "discarded"}.#{MORE_REMAIN if action.stopped_early?}"
    end

    # Nil without a fingerprint or a state, so a bare request cannot touch every job.
    def bulk_scope
      return SolidQueue::Job.where(id: ErrorGroups.new.job_ids_for(params[:fingerprint])) if params[:fingerprint].present?

      query = JobQuery.new(params)
      query.scope if query.state
    end

    def refuse_running(job)
      redirect_to job_path(job.id), alert: "Job #{job.id} is running and cannot be removed."
    end
  end
end
