# frozen_string_literal: true

module SolidOps
  module NavigationHelper
    NavLink = Data.define(:label, :path, :current, :count)

    # Groups of links. A section stays marked on all of its pages.
    def navigation
      [queue_links, data_links, extension_links].reject(&:empty?)
    end

    # The attribute that sets the theme before the first paint, from the cookie that the script writes.
    def theme
      cookies[:solid_ops_theme] if %w[light dark].include?(cookies[:solid_ops_theme])
    end

    # Links between pages of one section. pages maps a label to a path.
    def section_tabs(label, pages)
      tag.nav(class: "tabs", "aria-label": label) do
        safe_join(pages.map { |text, path| link_to(text, path, "aria-current": ("page" if current_page?(path))) })
      end
    end

    private

    def queue_links
      links = [section("Overview", solid_ops.root_path, controller_name == "dashboard" && action_name == "index")]
      return links unless solid_queue_available?

      links + [
        section("Jobs", solid_ops.jobs_path, controller_name == "jobs" && action_name != "errors"),
        section("Errors", solid_ops.errors_jobs_path, controller_name == "jobs" && action_name == "errors", failed_count),
        section("Queues", solid_ops.queues_path, controller_name == "queues"),
        (section("Batches", solid_ops.batches_path, controller_name == "batches") if batches_available?),
        section("Schedule", solid_ops.recurring_tasks_path, controller_name == "recurring_tasks"),
        section("Workers", solid_ops.processes_path, controller_name == "processes")
      ].compact
    end

    def data_links
      [
        (section("Cache", solid_ops.dashboard_cache_path, controller_name == "cache_entries" || action_name == "cache") if solid_cache_available?),
        (section("Cable", solid_ops.dashboard_cable_path, controller_name == "channels" || action_name == "cable") if solid_cable_available?),
        section("Activity", solid_ops.events_path, controller_name == "events" || (controller_name == "dashboard" && action_name == "jobs"))
      ].compact
    end

    def extension_links
      SolidOps.extensions.nav_items.filter_map do |item|
        path = item.path.call(self)
        section(item.label, path, request.path == path || request.path.start_with?("#{path}/"), item.count&.call(self)) if path
      end
    end

    def section(label, path, current, count = nil)
      NavLink.new(label: label, path: path, current: current, count: (capped(count) if count.to_i.positive?))
    end

    def capped(count)
      cap = ApplicationController::COUNT_CAP
      count > cap ? "#{number_with_delimiter(cap)}+" : number_with_delimiter(count)
    end
  end
end
