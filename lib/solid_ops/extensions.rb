# frozen_string_literal: true

module SolidOps
  # Public extension points for other gems and host apps.
  #
  #   SolidOps.extensions.nav_item(label: "Limits", path: ->(view) { view.limits_path })
  #   SolidOps.extensions.dashboard_panel("limits/panel")
  #   SolidOps.extensions.permit { |controller, action| action.name != "discard" || controller.current_user.admin? }
  class Extensions
    NavItem = Struct.new(:label, :path, keyword_init: true)

    # A change somebody makes or could make, such as "solid_ops/jobs", "bulk",
    # { "operation" => "retry" }. The names are those of the controller and action.
    Action = Struct.new(:controller, :name, :params, keyword_init: true)

    attr_reader :nav_items, :dashboard_panels

    def initialize
      @nav_items = []
      @dashboard_panels = []
      @authorizers = []
      @permissions = []
    end

    # path takes the view. The item is left out when it returns nil.
    def nav_item(label:, path:)
      @nav_items << NavItem.new(label: label, path: path)
    end

    # partial is rendered at the foot of the main dashboard.
    def dashboard_panel(partial)
      @dashboard_panels << partial
    end

    # Refuses a change unless the block returns true. The dashboard also hides the
    # buttons that would be refused, so the block runs for each button on a page:
    # keep it cheap, and decide from the action, not from the current request.
    def permit(&block)
      @permissions << block
    end

    def permitted?(controller, action)
      @permissions.all? { |permission| permission.call(controller, action) }
    end

    # Runs before every action that changes something. All blocks must agree. The
    # buttons stay visible: use permit when the answer depends only on the action.
    def authorize(&block)
      @authorizers << block
    end

    def authorized?(controller)
      @authorizers.all? { |authorizer| authorizer.call(controller) }
    end
  end
end
