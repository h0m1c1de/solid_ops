# frozen_string_literal: true

module SolidOps
  module ApplicationHelper
    def asset_url_for(name)
      solid_ops.asset_path(name, v: SolidOps::AssetsController.version)
    end

    def page_title(title, subtitle = nil, &actions)
      content_for(:title, title)
      tag.header(class: "head") do
        concat tag.div(tag.h1(title) + (subtitle ? tag.p(subtitle) : ""))
        concat tag.div(capture(&actions), class: "actions") if actions
      end
    end

    def stat(label, value, href: nil, tone: nil)
      tag.div(tag.dt(label) + tag.dd(href ? link_to(value, href) : value, class: tone))
    end

    # Other options, such as method and params, go to button_to.
    def action_button(label, path, confirm: nil, tone: nil, **)
      button_to(label, path, class: ["button", tone], form: { data: { confirm: confirm }.compact }, **)
    end

    def pretty_json(value)
      value = JSON.parse(value) if value.is_a?(String)
      JSON.pretty_generate(value)
    rescue JSON::ParserError, JSON::GeneratorError
      value.to_s
    end

    def format_duration(ms)
      return "—" unless ms

      if ms.zero?
        "0ms"
      elsif ms < 1
        format("%.3fms", ms)
      elsif ms < 1000
        format("%.1fms", ms)
      else
        format("%.2fs", ms / 1000.0)
      end
    end

    def format_time(t)
      t&.strftime("%H:%M:%S.%L")
    end

    def format_datetime(t)
      t&.strftime("%Y-%m-%d %H:%M:%S")
    end

    def format_bytes(bytes)
      return "—" unless bytes

      if bytes < 1024
        "#{bytes} B"
      elsif bytes < 1024 * 1024
        format("%.1f KB", bytes / 1024.0)
      elsif bytes < 1024 * 1024 * 1024
        format("%.1f MB", bytes / (1024.0 * 1024))
      else
        format("%.2f GB", bytes / (1024.0 * 1024 * 1024))
      end
    end

    def solid_component_available?(component)
      case component
      when :queue then defined?(SolidQueue)
      when :cache then defined?(SolidCache)
      when :cable then defined?(SolidCable)
      else false
      end
    end

    def time_ago_short(time)
      return "—" unless time

      time = Time.zone.parse(time) if time.is_a?(String)
      seconds = (Time.current - time).to_i
      case seconds
      when 0..59 then "#{seconds}s ago"
      when 60..3599 then "#{seconds / 60}m ago"
      when 3600..86_399 then "#{seconds / 3600}h ago"
      else "#{seconds / 86_400}d ago"
      end
    end

    def duration_since(time)
      return "—" unless time

      seconds = (Time.current - time).to_i
      if seconds < 60
        "#{seconds}s"
      elsif seconds < 3600
        "#{seconds / 60}m #{seconds % 60}s"
      elsif seconds < 86_400
        "#{seconds / 3600}h #{(seconds % 3600) / 60}m"
      else
        "#{seconds / 86_400}d #{(seconds % 86_400) / 3600}h"
      end
    end

    # Pagination page-number list with ellipsis gaps
    def pages_to_show(current, total)
      return (1..total).to_a if total <= 7

      pages = [1]
      pages << :gap if current > 3
      ((current - 1)..(current + 1)).each { |p| pages << p if p > 1 && p < total }
      pages << :gap if current < total - 2
      pages << total
      pages.uniq
    end
  end
end
