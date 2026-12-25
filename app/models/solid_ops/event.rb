# frozen_string_literal: true

module SolidOps
  class Event < ActiveRecord::Base
    self.table_name = "solid_ops_events"

    attribute :metadata, default: -> { {} }

    scope :recent, -> { order(occurred_at: :desc) }
    scope :chronological, -> { order(occurred_at: :asc) }
    scope :for_type, ->(t) { t.present? ? where(event_type: t) : all }
    scope :for_correlation, ->(cid) { cid.present? ? where(correlation_id: cid) : all }
    scope :for_request, ->(rid) { rid.present? ? where(request_id: rid) : all }
    scope :for_tenant, ->(tid) { tid.present? ? where(tenant_id: tid) : all }
    scope :for_actor, ->(aid) { aid.present? ? where(actor_id: aid) : all }
    scope :search_name, ->(q) { q.present? ? where("name LIKE ?", "%#{sanitize_sql_like(q)}%") : all }
    scope :since, ->(t) { t.present? ? where("occurred_at >= ?", t) : all }
    scope :before, ->(t) { t.present? ? where("occurred_at <= ?", t) : all }
    scope :older_than, ->(t) { where("occurred_at < ?", t) }

    # Component scopes. They list the types, because a LIKE cannot use the index
    # on event_type under most PostgreSQL collations.
    scope :cable_events, -> { where(event_type: %w[cable.broadcast]) }
    scope :job_events, -> { where(event_type: %w[job.enqueue job.perform_start job.perform]) }
    scope :cache_events, -> { where(event_type: %w[cache.read cache.write cache.delete]) }

    # Metadata scopes
    scope :cache_hits, -> { where(event_type: "cache.read").where("#{metadata_text_sql("hit")} IN ('true', '1')") }
    scope :failed_performs, -> { where(event_type: "job.perform").where("#{metadata_text_sql("exception")} IS NOT NULL") }

    # SQL that reads a top level metadata key as text, with JSON null as SQL NULL.
    # Booleans come back as 'true' on PostgreSQL and MySQL, and as '1' on SQLite.
    # The key is interpolated, so only pass literals.
    def self.metadata_text_sql(key)
      column = "#{quoted_table_name}.metadata"

      case connection.adapter_name
      when /postg/i then "#{column}->>'#{key}'"
      when /mysql|trilogy/i then "NULLIF(JSON_UNQUOTE(JSON_EXTRACT(#{column}, '$.#{key}')), 'null')"
      else "CAST(json_extract(#{column}, '$.#{key}') AS TEXT)"
      end
    end

    # Count, average and largest duration of each event type, by type.
    def self.totals_by_type
      group(:event_type)
        .select("event_type, COUNT(*) as event_count, AVG(duration_ms) as avg_duration, MAX(duration_ms) as max_duration")
        .index_by(&:event_type)
    end

    # The names with the most events.
    def self.busiest(limit = 20)
      group(:name)
        .select("name, COUNT(*) as event_count, AVG(duration_ms) as avg_duration")
        .order("event_count DESC")
        .limit(limit)
        .to_a
    end

    # Event counts per time slot, oldest first, with empty slots filled in.
    def self.timeline(from:, step:)
      counts = where(occurred_at: from..).group(Arel.sql(slot_sql(step.to_i))).count.transform_keys(&:to_i)

      ((from.to_i / step.to_i)..(Time.current.to_i / step.to_i)).map { |slot| [Time.zone.at(slot * step.to_i), counts.fetch(slot, 0)] }
    end

    def self.slot_sql(seconds)
      column = "#{quoted_table_name}.occurred_at"

      case connection.adapter_name
      when /postg/i then "FLOOR(EXTRACT(EPOCH FROM #{column}) / #{seconds})"
      when /mysql|trilogy/i then "TIMESTAMPDIFF(SECOND, '1970-01-01', #{column}) DIV #{seconds}"
      else "CAST(strftime('%s', #{column}) AS INTEGER) / #{seconds}"
      end
    end

    def self.purge!(before:)
      BatchDelete.call(older_than(before))
    end

    # Removes arguments that were recorded for jobs with log_arguments = false,
    # which every version before 1.0 did. Returns the number of events changed.
    def self.redact_arguments!
      hidden = job_events.distinct.pluck(:name).select do |name|
        job_class = name.safe_constantize
        job_class.respond_to?(:log_arguments?) && !job_class.log_arguments?
      end

      job_events.where(name: hidden).find_each.count do |event|
        event.metadata.key?("arguments") && event.update_columns(metadata: event.metadata.except("arguments"))
      end
    end

    def self.stats_since(since = 1.hour.ago)
      where("occurred_at >= ?", since)
        .group(:event_type)
        .select("event_type, COUNT(*) as event_count, AVG(duration_ms) as avg_duration")
    end
  end
end
