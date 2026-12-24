# frozen_string_literal: true

module SolidOps
  module ActionsHelper
    # nil when the person may not use the button. Other options go to button_to.
    def action_button(label, path, confirm: nil, tone: nil, **options)
      return unless permitted_change?(path, **options.slice(:method, :params))

      button_to(label, path, class: ["button", tone], form: { data: { confirm: confirm }.compact }, **options)
    end

    # Asks the extensions about a change before anyone tries it.
    def permitted_change?(path, method: :post, params: {})
      route = SolidOps::Engine.routes.recognize_path(path.delete_prefix(solid_ops.root_path.chomp("/")), method: method)
      params = params.to_h.merge(route.except(:controller, :action)).with_indifferent_access
      action = Extensions::Action.new(controller: route[:controller], name: route[:action], params: params)
      SolidOps.extensions.permitted?(controller, action)
    rescue ActionController::RoutingError
      true # Not a page of this dashboard, so not ours to judge
    end
  end
end
