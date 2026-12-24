# frozen_string_literal: true

namespace :solid_ops do
  desc "Purge events, failures and statuses older than the configured retention period"
  task purge: :environment do
    retention = SolidOps.configuration.retention_period
    unless retention
      puts "No retention_period configured. Set SolidOps.configure { |c| c.retention_period = 7.days }"
      next
    end

    SolidOps::PurgeJob.perform_now
    puts "SolidOps: Purged rows older than #{retention.inspect}"
  end

  desc "Remove recorded arguments of jobs that set log_arguments = false"
  task redact_arguments: :environment do
    Rails.application.eager_load!
    puts "SolidOps: removed the arguments from #{SolidOps::Event.redact_arguments!} events"
  end

  desc "List what a move from Sidekiq to Solid Queue has to change"
  task sidekiq_scan: :environment do
    puts SolidOps::SidekiqScan.new(Rails.root).report
  end

  desc "Exit with an error when no worker is alive or jobs wait too long"
  task health: :environment do
    check = SolidOps::HealthCheck.new
    abort "SolidOps: failing (#{check.failures.join(", ")})" unless check.healthy?

    puts "SolidOps: ok"
  end

  desc "Show event count and storage stats"
  task stats: :environment do
    total = SolidOps::Event.count
    oldest = SolidOps::Event.minimum(:occurred_at)
    newest = SolidOps::Event.maximum(:occurred_at)

    puts "SolidOps Event Stats"
    puts "  Total events: #{total}"
    puts "  Oldest: #{oldest || "none"}"
    puts "  Newest: #{newest || "none"}"
    puts ""
    SolidOps::Event.group(:event_type).count.sort_by { |_, v| -v }.each do |type, count|
      puts "  #{type}: #{count}"
    end
  end
end
