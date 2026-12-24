# frozen_string_literal: true

module SolidOps
  module CacheHelper
    # The decoded value of a cache entry, or nil when the store cannot read it.
    def cache_value_preview(entry)
      return unless Rails.cache.respond_to?(:deserialize_entry, true)

      value = Rails.cache.send(:deserialize_entry, entry.value)&.value
      text = value.is_a?(Hash) || value.is_a?(Array) ? pretty_json(value) : value.to_s
      text.dup.force_encoding("UTF-8").scrub.truncate(10_000)
    rescue StandardError
      nil
    end
  end
end
