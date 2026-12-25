# frozen_string_literal: true

require "rails_helper"
require "tmpdir"

RSpec.describe SolidOps::Backtrace do
  around do |example|
    Dir.mktmpdir do |directory|
      @root = File.realpath(directory)
      FileUtils.mkdir_p(["#{@root}/app/jobs", "#{@root}/config"])
      File.write("#{@root}/app/jobs/charge_job.rb", (1..10).map { |number| "line #{number}\n" }.join)
      File.write("#{@root}/config/master.rb", "secret\n")
      example.run
    end
  end

  def trace(*lines)
    described_class.new(lines, root: @root)
  end

  it "finds the first line of the application, below the lines of gems" do
    found = trace("/gems/http/lib/http.rb:3:in 'get'", "#{@root}/app/jobs/charge_job.rb:5:in 'perform'")

    expect(found.location).to eq("app/jobs/charge_job.rb:5")
    expect(found.excerpt.map(&:number)).to eq((2..8).to_a)
    expect(found.excerpt.find(&:raised).text).to eq("line 5")
  end

  it "keeps the numbers right at the start of a file" do
    expect(trace("app/jobs/charge_job.rb:1").excerpt.map { |line| [line.number, line.raised] }).to eq([[1, true], [2, false], [3, false], [4, false]])
  end

  it "shows nothing for a file that is shorter now, or gone" do
    expect(trace("app/jobs/charge_job.rb:99").excerpt).to be_empty
    expect(trace("app/jobs/gone_job.rb:1").excerpt).to be_empty
  end

  it "does not leave the source directories" do
    File.symlink("#{@root}/config/master.rb", "#{@root}/app/link.rb")

    ["config/master.rb:1", "app/../config/master.rb:1", "app/link.rb:1"].each { |line| expect(trace(line).excerpt).to be_empty }
  end

  it "shows no code when the application says so" do
    SolidOps.configuration.show_source = false
    expect(trace("app/jobs/charge_job.rb:5").excerpt).to be_empty
  end

  it "copes with an error that has no backtrace" do
    expect(described_class.new(nil)).to have_attributes(location: nil, excerpt: [], lines: [])
  end
end
