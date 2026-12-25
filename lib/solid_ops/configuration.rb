# frozen_string_literal: true

module SolidOps
  class Configuration
    attr_accessor :enabled, :max_payload_bytes, :redactor,
                  :retention_period, :sample_rate,
                  :tenant_resolver, :actor_resolver,
                  :auth_check, :allow_unauthenticated,
                  :async_recording, :flush_interval,
                  :health_max_latency, :current_attributes,
                  :live_interval, :show_source

    def initialize
      @enabled = true
      @max_payload_bytes = 10_000
      @redactor = nil
      @retention_period = 7.days       # Auto-purge events older than this
      @sample_rate = 1.0               # 1.0 = capture everything, 0.1 = 10%
      @tenant_resolver = nil           # ->(request) { request.subdomain }
      @actor_resolver = nil            # ->(request) { request.env["warden"]&.user&.id }
      @auth_check = nil                # ->(controller) { controller.current_user&.admin? }
      @allow_unauthenticated = false   # true when the route itself is protected
      @async_recording = !Rails.env.test?
      @flush_interval = 2              # Seconds between background writes
      @health_max_latency = nil        # Oldest ready job allowed by the health probe
      @current_attributes = []         # Class names, such as "Current", whose values jobs keep
      @live_interval = 5               # Seconds between updates of an open page, nil for none
      @show_source = true              # Show the code around the line that raised an error
    end

    # Without an auth_check the dashboard is closed, except in development and test.
    def open_access?
      allow_unauthenticated || (auth_check.nil? && Rails.env.local?)
    end

    def sample?
      return true if sample_rate >= 1.0
      return false if sample_rate <= 0.0

      rand < sample_rate
    end
  end
end
