# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::ActionsHelper, type: :helper do
  before do
    helper.define_singleton_method(:solid_ops) { SolidOps::Engine.routes.url_helpers }
    SolidOps.extensions.permit { false }
  end

  it "keeps a button that leads outside the dashboard" do
    expect(helper.action_button("Deploy", "/somewhere/else")).to include("Deploy")
  end
end
