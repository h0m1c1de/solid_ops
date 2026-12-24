# frozen_string_literal: true

module SolidQueueHelpers
  # Creates a job through the real model, so it gets the execution its state needs.
  def create_job(class_name: "TestJob", state: "ready", queue_name: "default", error: nil, **attributes)
    attributes[:scheduled_at] ||= 1.hour.from_now if state == "scheduled"
    attributes[:finished_at] ||= Time.current if state == "finished"
    job = SolidQueue::Job.create!(
      class_name: class_name, queue_name: queue_name, active_job_id: SecureRandom.uuid,
      arguments: { "job_class" => class_name, "arguments" => attributes.delete(:args) || [] }, **attributes
    )
    move_job(job, state, error || RuntimeError.new("boom"))
    job.reload
  end

  def create_process(kind: "Worker", heartbeat: Time.current)
    SolidQueue::Process.create!(kind: kind, name: "#{kind}-#{SecureRandom.hex(4)}", pid: 1, hostname: "host", last_heartbeat_at: heartbeat)
  end

  private

  def move_job(job, state, error)
    return if %w[ready scheduled].include?(state)

    job.ready_execution&.destroy!
    SolidQueue::ClaimedExecution.create!(job: job, process_id: create_process.id) if state == "claimed"
    SolidQueue::FailedExecution.create!(job: job, exception: error) if state == "failed"
  end
end
