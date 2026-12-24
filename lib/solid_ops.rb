# frozen_string_literal: true

require "rails"
require_relative "solid_ops/version"
require_relative "solid_ops/configuration"
require_relative "solid_ops/current"
require_relative "solid_ops/context"
require_relative "solid_ops/middleware"
require_relative "solid_ops/job_extension"
require_relative "solid_ops/recorder"
require_relative "solid_ops/extensions"
require_relative "solid_ops/trackable"
require_relative "solid_ops/unique"
require_relative "solid_ops/sidekiq_compat"
require_relative "solid_ops/sidekiq_scan"
require_relative "solid_ops/subscribers"
require_relative "solid_ops/engine"

module SolidOps
  class Error < StandardError; end

  class << self
    def configuration
      @configuration ||= SolidOps::Configuration.new
    end

    def configure
      yield(configuration)
    end

    def extensions
      @extensions ||= Extensions.new
    end

    def recorder
      @recorder ||= Recorder.new
    end

    # State and progress of a job that includes SolidOps::Trackable, or nil.
    def status(job_id)
      JobStatus.find_by(active_job_id: job_id)
    end
  end
end
