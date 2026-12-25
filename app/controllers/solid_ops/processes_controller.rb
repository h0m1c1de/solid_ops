# frozen_string_literal: true

module SolidOps
  class ProcessesController < ApplicationController
    before_action :require_solid_queue!

    def index
      @processes = SolidQueue::Process.order(:hostname, created_at: :desc).to_a
      @busy = SolidQueue::ClaimedExecution.group(:process_id).count
    end
  end
end
