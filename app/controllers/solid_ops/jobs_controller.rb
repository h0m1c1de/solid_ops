# frozen_string_literal: true

module SolidOps
  class JobsController < ApplicationController
    before_action :require_solid_queue!

    MORE_REMAIN = " More remain, so run it again."

    # Running jobs that somebody marked as expected, kept in the session.
    EXPECTED_LIMIT = 20

    CAUSES_SHOWN = 50

    def index
      @query = JobQuery.new(params)
      @jobs = paginate(@query.scope.includes(*JOB_EXECUTIONS).order(id: :desc))
      @queue_names = QueueNames.all
      # Counting every state under a filter would read the whole table six times.
      @state_counts = JobQuery::STATES.index_with { |state| capped_count(JobQuery.new(state: state).scope) } if @query.filters.except(:state).empty?
      load_details(SolidQueue::Job.find_by(id: params[:job])) if params[:job].present?
    end

    def show
      load_details(SolidQueue::Job.find(params[:id]))
    end

    # Both lists are filters of the index since 1.1. Bookmarks keep working.
    def running
      redirect_to jobs_path(state: "claimed")
    end

    def failed
      redirect_to jobs_path(state: "failed")
    end

    def errors
      @error_groups = ErrorGroups.new
      @groups = @error_groups.groups
      @group = @error_groups.find(params[:group]) || @groups.first
      @trial = RetryTrial.find(params[:trying]) if params[:trying].present?
      # Once the only job of a cause is retried its group is gone, but its result matters.
      @group = nil if @trial && @group && @group.fingerprint != params[:group]
    end

    # Applies to checked jobs, to a fingerprint from the errors page, or to the
    # current filters. With only: a single job of the fingerprint is retried, and
    # the errors page follows it.
    def bulk
      operation = params[:operation].to_s
      scope = bulk_scope
      return head(:bad_request) unless BulkJobAction::OPERATIONS.include?(operation) && scope

      notice = change_jobs(scope, operation, "jobs")
      return redirect_to(errors_jobs_path(group: params[:fingerprint], trying: params[:only])) if params[:only].present? && operation == "retry"

      params[:fingerprint].present? ? redirect_to(errors_jobs_path, notice: notice) : redirect_back(fallback_location: jobs_path, notice: notice)
    end

    # Takes a slow job off the overview until it has run for twice as long.
    def expect
      job = SolidQueue::Job.joins(:claimed_execution).find(params[:id])
      expected = (session[:solid_ops_expected] || {}).to_a.last(EXPECTED_LIMIT - 1).to_h
      session[:solid_ops_expected] = expected.merge(job.id.to_s => (Time.current + SlowJobs.elapsed(job)).to_i)
      redirect_back fallback_location: root_path, notice: "Job #{job.id} is off the overview. It comes back if it runs for twice as long."
    end

    def retry
      job = SolidQueue::Job.find(params[:id])
      job.retry
      redirect_back fallback_location: jobs_path(state: "failed"), notice: "Job #{job.id} queued for retry."
    end

    def discard
      job = SolidQueue::Job.find(params[:id])
      return refuse_running(job) if job.claimed?

      SolidOps::BulkJobAction.new(SolidQueue::Job.where(id: job.id), "discard").call
      redirect_to jobs_path(state: "failed"), notice: "Job #{job.id} discarded."
    end

    def retry_all
      redirect_to jobs_path(state: "failed"), notice: change_jobs(JobQuery.new(state: "failed").scope, "retry", "failed jobs")
    end

    def discard_all
      redirect_to jobs_path(state: "failed"), notice: change_jobs(JobQuery.new(state: "failed").scope, "discard", "failed jobs")
    end

    def clear_finished
      count = BatchDelete.call(SolidQueue::Job.clearable, time_limit: BulkJobAction::TIME_LIMIT)
      more = MORE_REMAIN if SolidQueue::Job.clearable.exists?
      redirect_to jobs_path(state: "finished"), notice: "#{count} finished jobs cleared.#{more}"
    end

    def destroy
      job = SolidQueue::Job.find(params[:id])
      return refuse_running(job) if job.claimed?

      job.destroy
      redirect_to jobs_path, notice: "Job #{params[:id]} deleted."
    end

    private

    def load_details(job)
      return unless job

      @job = job
      @failures = job_tables_available? ? JobFailure.for_job(job.active_job_id).recent.limit(25).to_a : []
      @status = SolidOps.status(job.active_job_id) if job_tables_available?
      @slow = SlowJobs.new([job]).find(job) if job.claimed?
      @fingerprint = ErrorGroups.fingerprint(job.failed_execution) if job.failed?
    end

    # Runs the change and describes it.
    def change_jobs(scope, operation, label)
      action = BulkJobAction.new(scope, operation)
      count = action.call
      label = label.singularize if count == 1
      "#{count} #{label} #{operation == "retry" ? "queued for retry" : "discarded"}.#{MORE_REMAIN if action.stopped_early?}"
    end

    # Nil without checked jobs, a fingerprint or a state, so a bare request cannot
    # touch every job.
    def bulk_scope
      return SolidQueue::Job.where(id: Array(params[:ids]).first(BulkJobAction::BATCH_SIZE)) if params[:ids].present?

      if params[:fingerprint].present?
        ids = ErrorGroups.new.job_ids_for(params[:fingerprint])
        ids &= [params[:only].to_i] if params[:only].present?
        return SolidQueue::Job.where(id: ids)
      end

      query = JobQuery.new(params)
      query.scope if query.state
    end

    def refuse_running(job)
      redirect_to job_path(job.id), alert: "Job #{job.id} is running and cannot be removed."
    end
  end
end
