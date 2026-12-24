# frozen_string_literal: true

module SolidOps
  # Public extension points for other gems and host apps.
  #
  #   SolidOps.extensions.nav_item(label: "Limits", path: ->(view) { view.limits_path })
  #   SolidOps.extensions.dashboard_panel("limits/panel")
  #   SolidOps.extensions.authorize { |controller| controller.current_user.operator? }
  class Extensions
    NavItem = Struct.new(:label, :path, keyword_init: true)

    attr_reader :nav_items, :dashboard_panels

    def initialize
      @nav_items = []
      @dashboard_panels = []
      @authorizers = []
    end

    def nav_item(label:, path:)
      @nav_items << NavItem.new(label: label, path: path)
    end

    # partial is rendered at the foot of the main dashboard.
    def dashboard_panel(partial)
      @dashboard_panels << partial
    end

    # Runs before every action that changes something. All blocks must agree.
    def authorize(&block)
      @authorizers << block
    end

    def authorized?(controller)
      @authorizers.all? { |authorizer| authorizer.call(controller) }
    end
  end
end
