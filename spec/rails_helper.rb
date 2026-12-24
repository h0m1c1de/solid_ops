# frozen_string_literal: true

require "simplecov"
SimpleCov.start do
  add_filter "/spec/"
  add_filter "/lib/generators/" # Generator tested separately, hard to unit-test fully
  enable_coverage :branch

  minimum_coverage line: 95, branch: 85
  minimum_coverage_by_file line: 80

  add_group "Lib",         "lib"
  add_group "Controllers", "app/controllers"
  add_group "Models",      "app/models"
  add_group "Helpers",     "app/helpers"
end

ENV["RAILS_ENV"] = "test"

require_relative "dummy/config/environment"

require "rspec/rails"

# Prevent database truncation if the environment is production
abort("The Rails environment is running in production mode!") if Rails.env.production?

# Schema setup: the schemas that the installed Solid gems ship, plus our own
# migration, so specs run against the tables a host application really has.
# In memory SQLite by default; set DATABASE_URL for PostgreSQL or MySQL.
ActiveRecord::Base.establish_connection(ENV["DATABASE_URL"] || { adapter: "sqlite3", database: ":memory:" })

ActiveRecord::Migration.suppress_messages do
  # MySQL refuses to drop referenced tables when a schema is loaded a second time.
  ActiveRecord::Base.connection.disable_referential_integrity do
    { "solid_queue" => "queue", "solid_cache" => "cache", "solid_cable" => "cable" }.each do |gem_name, component|
      templates = File.join(Gem.loaded_specs.fetch(gem_name).full_gem_path, "lib/generators", gem_name, "install/templates")
      load File.join(templates, "db", "#{component}_schema.rb")
    end
  end

  ActiveRecord::Base.connection.drop_table(:solid_ops_events, if_exists: true)
  require File.expand_path("../db/migrate/20260224000100_create_solid_ops_events", __dir__)
  CreateSolidOpsEvents.new.migrate(:up)
end

RSpec.configure do |config|
  config.use_transactional_fixtures = true
  config.infer_spec_type_from_file_location!
  config.filter_rails_from_backtrace!
  config.raise_errors_for_deprecations!

  config.example_status_persistence_file_path = ".rspec_status"
  config.disable_monkey_patching!

  config.expect_with :rspec do |c|
    c.syntax = :expect
  end

  # Reset SolidOps config between tests
  config.before(:each) do
    SolidOps.instance_variable_set(:@configuration, SolidOps::Configuration.new)
    SolidOps::Current.reset
  end
end
