# frozen_string_literal: true

module SolidOps
  # Open to load balancers and orchestrators, so it names only what failed.
  class HealthController < ActionController::Base
    def show
      check = HealthCheck.new

      render json: { status: check.healthy? ? "ok" : "failing", failures: check.failures },
             status: check.healthy? ? :ok : :service_unavailable
    end
  end
end
