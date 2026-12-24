# frozen_string_literal: true

require "rails_helper"
require "tmpdir"

RSpec.describe SolidOps::SidekiqScan do
  around { |example| Dir.mktmpdir { |dir| (@root = Pathname(dir)) && example.run } }

  def write(path, text)
    @root.join(path).dirname.mkpath
    @root.join(path).write(text)
  end

  it "finds each use with its line and its replacement" do
    write "app/jobs/a_job.rb", "class AJob\n  include Sidekiq::Job\n  # include Sidekiq::Job\n  sidekiq_options lock: :until_executed\nend\n"
    write "config/sidekiq.yml", ":queues: [default]\n"

    expect(described_class.new(@root).findings).to match(
      [
        have_attributes(path: "app/jobs/a_job.rb", line: 2, level: :ready),
        have_attributes(path: "app/jobs/a_job.rb", line: 4, level: :change, advice: /unique_for/),
        have_attributes(path: "config/sidekiq.yml", level: :change, advice: %r{config/queue.yml})
      ]
    )
  end

  it "reports findings by the work they need" do
    write "Gemfile", %(gem "sidekiq"\n)
    write "lib/limits.rb", "Sidekiq::Limiter.window('x', 1, :second)\n"

    expect(described_class.new(@root).report)
      .to match(%r{Needs a code change \(1\)\n  Gemfile:1.*Needs a decision \(1\)\n  lib/limits\.rb:1.*Check by hand}m)
  end

  it "says so when there is nothing to change" do
    expect(described_class.new(@root).report).to eq("No Sidekiq usage found.")
  end
end
