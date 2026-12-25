# frozen_string_literal: true

module SolidOps
  class ChannelsController < ApplicationController
    before_action :require_solid_cable!

    def index
      @total_messages = SolidCable::Message.count
      @channels = SolidCable::Message
                  .group(:channel)
                  .select("channel, COUNT(*) as message_count, MAX(created_at) as last_message_at")
                  .order(Arel.sql("COUNT(*) DESC"))
                  .limit(100)
                  .to_a
    end

    def show
      @channel = params[:id]
      messages = SolidCable::Message.where(channel: @channel)
      # Only the hash of a channel has an index.
      messages = messages.where(channel_hash: SolidCable::Message.channel_hash_for(@channel)) if SolidCable::Message.respond_to?(:channel_hash_for)
      @messages = messages.order(id: :desc).limit(100).to_a
    end

    def trim
      count = BatchDelete.call(SolidCable::Message.where("created_at < ?", 1.hour.ago))
      redirect_to channels_path, notice: "#{count} old messages trimmed."
    end
  end
end
