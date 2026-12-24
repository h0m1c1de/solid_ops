# frozen_string_literal: true

require "rails_helper"
require "rake"

RSpec.describe "SolidOps rake tasks" do
  around do |example|
    previous = Rake.application
    Rake.application = Rake::Application.new
    Rails.application.load_tasks
    example.run
  ensure
    Rake.application = previous
  end

  it "remove hidden arguments, and run once for each call" do
    allow(SolidOps::Event).to receive(:redact_arguments!).and_return(2)

    expect { Rake::Task["solid_ops:redact_arguments"].invoke }.to output("SolidOps: removed the arguments from 2 events\n").to_stdout
    expect(SolidOps::Event).to have_received(:redact_arguments!).once
  end
end
