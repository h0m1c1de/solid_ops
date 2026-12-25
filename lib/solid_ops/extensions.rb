# frozen_string_literal: true

module SolidOps
  # Public extension points for other gems and host apps.
  #
  #   SolidOps.extensions.nav_item(label: "Limits", path: ->(view) { view.limits_path })
  #   SolidOps.extensions.dashboard_panel("limits/panel")
  #   SolidOps.extensions.permit { |controller, action| action.name != "discard" || controller.current_user.admin? }
  class Extensions
    NavItem = Data.define(:label, :path, :count)

    # A change somebody makes or could make, such as "solid_ops/jobs", "bulk",
    # { "operation" => "retry" }. The names are those of the controller and action.
    Action = Struct.new(:controller, :name, :params, keyword_init: true)

    attr_reader :nav_items, :dashboard_panels

    def initialize
      @nav_items = []
      @dashboard_panels = []
      @authorizers = []
      @permissions = []
      @attention = []
    end

    # path takes the view. The item is left out when it returns nil. count takes the
    # view too, runs on every page, and is shown beside the label unless it is zero.
    def nav_item(label:, path:, count: nil)
      @nav_items << NavItem.new(label: label, path: path, count: count)
    end

    # Adds to the list that opens the overview. The block takes the view and returns
    # hashes with the fields of SolidOps::Attention::Item, such as
    #   { tone: "bad", figure: "3", title: "Three", detail: "Why", label: "Open", path: "/x" }
    def attention(&block)
      @attention << block
    end

    def attention_items(view)
      @attention.flat_map { |block| Array(block.call(view)) }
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
