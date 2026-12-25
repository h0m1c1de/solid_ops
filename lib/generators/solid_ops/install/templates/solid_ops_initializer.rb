# frozen_string_literal: true

SolidOps.configure do |config|
  # Enable or disable event capture entirely.
  # config.enabled = true

  # Maximum size (in bytes) for metadata payloads before truncation.
  # config.max_payload_bytes = 10_000

  # Sampling rate: 1.0 = capture everything, 0.1 = capture 10%, 0.0 = capture nothing.
  # Useful for high-traffic apps where you don't need every single event.
  # config.sample_rate = 1.0

  # How long to keep events before automatic purge.
  # Run `rake solid_ops:purge` via cron, or enqueue SolidOps::PurgeJob on a schedule.
  # config.retention_period = 7.days

  # Optional redactor proc — receives metadata hash, returns sanitised hash.
  # Useful for stripping PII or secrets before storage.
  # config.redactor = ->(meta) { meta.except(:password, :token) }

  # Tenant resolver — called with the Rack request to extract tenant ID.
  # config.tenant_resolver = ->(request) { request.subdomain }

  # Actor resolver — called with the Rack request to extract actor/user ID.
  # config.actor_resolver = ->(request) { request.env["warden"]&.user&.id }

  # CurrentAttributes classes whose values a job keeps from where it was enqueued.
  # They are stored with the job, so keep secrets out of them.
  # config.current_attributes = ["Current"]

  # Authentication check: return true to allow access, false to deny.
  # Without it the dashboard answers 401 everywhere except development and test.
  # config.auth_check = ->(controller) { controller.current_user&.admin? }

  # Set this instead if your routes already protect the mounted engine.
  # config.allow_unauthenticated = true

  # Events are buffered in memory and written in bulk this often, in seconds.
  # config.flush_interval = 2

  # Fail the /solid_ops/health probe when a ready job has waited longer than this.
  # config.health_max_latency = 5.minutes

  # An open dashboard page updates itself this often, in seconds. nil turns it off.
  # config.live_interval = 5

  # The errors page shows the lines of your code around the one that failed.
  # config.show_source = true
end
