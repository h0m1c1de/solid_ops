# frozen_string_literal: true

module SolidOps
  class BatchesController < ApplicationController
    before_action :require_solid_queue!
    before_action :require_batches!

    def index
      @batches = paginate(SolidQueue::Batch.order(id: :desc))
      # total_jobs is live, but failed_jobs is only written when a batch ends.
      @pending = SolidQueue::BatchExecution.where(batch_id: @batches.map(&:id)).group(:batch_id).count
    end

    def show
      @batch = SolidQueue::Batch.find(params[:id])
      @pending = @batch.batch_executions.count
      @jobs = paginate(SolidQueue::Job.where(batch_id: @batch.id).includes(*JOB_EXECUTIONS).order(id: :desc))
    end

    private

    def require_batches!
      return if batches_available?

      render "solid_ops/batches/unavailable", status: :service_unavailable
    end
  end
end
