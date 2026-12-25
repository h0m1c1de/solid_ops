# frozen_string_literal: true

module SolidOps
  class QueuesController < ApplicationController
    before_action :require_solid_queue!

    def index
      @lanes = QueueLanes.new
    end

    # The jobs of a queue are a filter of the job list.
    def show
      redirect_to jobs_path(queue: params[:id])
    end

    def pause
      SolidQueue::Pause.create!(queue_name: params[:id])
      back_with "Queue '#{params[:id]}' paused. Its jobs wait until you resume it."
    rescue ActiveRecord::RecordNotUnique
      back_with "Queue '#{params[:id]}' is already paused."
    end

    def resume
      SolidQueue::Pause.where(queue_name: params[:id]).delete_all
      back_with "Queue '#{params[:id]}' resumed."
    end

    private

    def back_with(notice)
      redirect_back fallback_location: queues_path, notice: notice
    end
  end
end
