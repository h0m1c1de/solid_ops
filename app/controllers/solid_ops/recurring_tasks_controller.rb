# frozen_string_literal: true

module SolidOps
  class RecurringTasksController < ApplicationController
    before_action :require_solid_queue!
    before_action :require_dynamic_tasks!, only: %i[create destroy]

    def index
      @tasks = SolidQueue::RecurringTask.order(:key).to_a
      @last_runs = SolidQueue::RecurringExecution.where(task_key: @tasks.map(&:key)).group(:task_key).maximum(:run_at)
    end

    # Accepts job classes only. A command would let a dashboard user run any Ruby.
    def create
      SolidQueue.schedule_recurring_task(task_params[:key], **task_options)
      redirect_to recurring_tasks_path, notice: "Task '#{task_params[:key]}' scheduled."
    rescue ActiveRecord::RecordInvalid => e
      redirect_to recurring_tasks_path, alert: e.message
    rescue ActiveRecord::RecordNotUnique
      redirect_to recurring_tasks_path, alert: "A task named '#{task_params[:key]}' already exists."
    rescue ArgumentError, JSON::ParserError => e
      redirect_to recurring_tasks_path, alert: "Could not schedule the task: #{e.message}"
    end

    def run
      task = SolidQueue::RecurringTask.find_by!(key: params[:id])

      if task.enqueue(at: Time.current)
        redirect_to recurring_tasks_path, notice: "Task '#{task.key}' enqueued."
      else
        redirect_to recurring_tasks_path, alert: "Task '#{task.key}' could not be enqueued. Check the application log."
      end
    end

    def destroy
      SolidQueue.unschedule_recurring_task(params[:id])
      redirect_to recurring_tasks_path, notice: "Task '#{params[:id]}' removed."
    end

    private

    def require_dynamic_tasks!
      return if dynamic_tasks_available?

      redirect_to recurring_tasks_path, alert: "Creating and removing tasks needs Solid Queue 1.4 or later."
    end

    def task_params
      params.require(:task).permit(:key, :job_class, :schedule, :queue, :arguments)
    end

    def task_options
      raise ArgumentError, "key can't be blank" if task_params[:key].blank?

      {
        class: job_class_name,
        schedule: task_params[:schedule],
        queue: task_params[:queue].presence,
        args: task_arguments
      }.compact
    end

    def job_class_name
      name = task_params[:job_class].to_s
      job_class = name.safe_constantize
      raise ArgumentError, "#{name.inspect} is not an Active Job class" unless job_class.is_a?(Class) && job_class < ActiveJob::Base

      name
    end

    def task_arguments
      return if task_params[:arguments].blank?

      JSON.parse(task_params[:arguments]).tap do |arguments|
        raise ArgumentError, "arguments must be a JSON array" unless arguments.is_a?(Array)
      end
    end
  end
end
