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

  it "covers middleware, tests, process files and what it has no rule for" do
    write "Procfile", "web: bin/rails server\nworker: bundle exec sidekiq -C config/sidekiq.yml\n"
    write "config/initializers/sidekiq.rb", %(Sidekiq::CurrentAttributes.persist("Current")\nSidekiq.strict_args!\n)
    write "lib/timer.rb", "include Sidekiq::ServerMiddleware\n"
    write "test/a_test.rb", "ReportWorker.drain\nSidekiq::Worker.clear_all\nassert ReportWorker.jobs.empty?\n"

    expect(described_class.new(@root).findings.map { |f| [f.path, f.line, f.advice] }).to match(
      [
        ["Procfile", 2, %r{bin/jobs}],
        ["config/initializers/sidekiq.rb", 1, /config.current_attributes/],
        ["config/initializers/sidekiq.rb", 2, /check it by hand/],
        ["lib/timer.rb", 1, /around_perform/],
        *(1..3).map { |line| ["test/a_test.rb", line, /perform_enqueued_jobs/] }
      ]
    )
  end

  it "stops listing options once no class includes Sidekiq::Job" do
    write "app/jobs/a_job.rb", "class AJob < ApplicationJob\n  include SolidOps::SidekiqCompat\n  sidekiq_options retry: 3, dead: false\nend\n"
    expect(described_class.new(@root).findings).to be_empty

    write "app/jobs/b_job.rb", "class BJob\n  include Sidekiq::Job\nend\n"
    expect(described_class.new(@root).findings.map { |f| [f.path, f.line] }).to eq([["app/jobs/a_job.rb", 3], ["app/jobs/b_job.rb", 2]])
  end

  it "says so when there is nothing to change" do
    expect(described_class.new(@root).report).to eq("Nothing left to change for a move from Sidekiq.")
  end
end
