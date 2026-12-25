# frozen_string_literal: true

module SolidOps
  # Serves the dashboard's own files, so it works without an asset pipeline.
  class AssetsController < ActionController::Base
    skip_forgery_protection

    ROOT = SolidOps::Engine.root.join("app/assets/solid_ops")
    TYPES = { "application.css" => "text/css", "application.js" => "text/javascript", "archivo.woff2" => "font/woff2" }.freeze

    def self.version
      @version ||= Digest::SHA256.hexdigest(TYPES.keys.map { |name| ROOT.join(name).binread }.join).first(12)
    end

    def show
      name = params[:name].to_s
      return head(:not_found) unless TYPES.key?(name)

      expires_in 1.year, public: true
      send_file ROOT.join(name), type: TYPES.fetch(name), disposition: "inline"
    end
  end
end
