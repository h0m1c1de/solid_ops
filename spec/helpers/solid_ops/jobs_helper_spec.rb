# frozen_string_literal: true

require "rails_helper"

RSpec.describe SolidOps::JobsHelper, type: :helper do
  describe "#state_tag" do
    it "names the state in words and adds its tone" do
      expect(helper.state_tag("failed")).to eq('<span class="state bad">failed</span>')
    end

    it "has no tone for unknown states" do
      expect(helper.state_tag("other")).to eq('<span class="state">other</span>')
    end
  end

  describe "#job_error" do
    it "reads the hash that Solid Queue stores" do
      expect(helper.job_error(create_job(state: "failed", error: KeyError.new("x")))).to include("exception_class" => "KeyError", "message" => "x")
    end

    it "reads plain text" do
      job = create_job(state: "failed")
      job.failed_execution.update!(error: "text")

      expect(helper.job_error(job)).to eq("message" => "text")
    end
  end
end
