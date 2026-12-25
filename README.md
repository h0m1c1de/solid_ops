# SolidOps

Rails-native observability and control plane for the **Solid Trifecta** — [Solid Queue](https://github.com/rails/solid_queue), [Solid Cache](https://github.com/rails/solid_cache), and [Solid Cable](https://github.com/rails/solid_cable).

A mountable Rails engine: a dashboard for your jobs, cache and broadcasts, and the job features that people miss when they move from Sidekiq. No Redis, no asset pipeline and no JavaScript packages.

![Ruby](https://img.shields.io/badge/ruby-%3E%3D%203.2-red) ![Rails](https://img.shields.io/badge/rails-%3E%3D%207.1-red) ![License](https://img.shields.io/badge/license-MIT-green)

## Quick Start

Get SolidOps running in a fresh Rails app in under two minutes:

```bash
# 1. Add the gem
bundle add solid_ops

# 2. Run the installer (installs Solid Queue/Cache/Cable if missing)
bin/rails generate solid_ops:install --all

# 3. Update config/database.yml for multi-database (see "Database setup" below)

# 4. Create databases and run migrations (safe for existing apps — never drops data)
bin/rails db:prepare

# 5. Start your app and visit the dashboard
bin/rails server
# → http://localhost:3000/solid_ops
```

The dashboard works immediately — enqueue a job, write to cache, or broadcast on Cable, then refresh the SolidOps dashboard to see events flowing in.

## Features

**Observability** — automatic event capture via ActiveSupport instrumentation:
- Job lifecycle tracking (enqueue, perform_start, perform)
- Cache operation monitoring (read, write, delete with hit/miss rates)
- Cable broadcast tracking
- Correlation IDs across request → job → cache flows
- Configurable sampling, redaction, and retention

**Queue Management** (Solid Queue):
- An overview that opens with what needs you: new errors, stuck jobs, paused queues and dead workers
- Pages that update themselves, on a phone too, in light and dark
- Job browser with filters by state, queue, class, error, age and text, plus bulk retry and discard of the filtered set or of checked jobs
- Error groups: failures by cause, with the code that raised them. Retry one job first, then the rest
- Failure history: every failed attempt stays visible after a retry succeeds
- Batches with live progress (Solid Queue 1.7 or later)
- Recurring tasks: last and next run, run now, and add or remove tasks at runtime (Solid Queue 1.4 or later)
- Queues with pause and resume, processes with heartbeats
- Health probe for load balancers and orchestrators

**Job Features**:
- [Unique jobs](#unique-jobs)
- [Status and progress](#status-and-progress)
- [Current attributes](#current-attributes) inside jobs
- [Sidekiq migration kit](#moving-from-sidekiq) and a [step by step guide](docs/switching_from_sidekiq.md)

**Cache Management** (Solid Cache):
- Browse and search cache entries
- Inspect individual entries
- Delete entries or clear all

**Channel Management** (Solid Cable):
- Channel overview with message counts
- Message inspection per channel
- Trim old messages

## Installation

Add to your Gemfile:

```ruby
gem "solid_ops"
```

Run the install generator:

```bash
bundle install
bin/rails generate solid_ops:install
```

The generator will ask if you want to install all Solid components. Say yes and it handles everything — adds the gems, runs their installers, and migrates all databases.

### Install options

```bash
# Interactive — asks what you want
bin/rails generate solid_ops:install

# Install everything at once (no prompts)
bin/rails generate solid_ops:install --all

# Pick specific components
bin/rails generate solid_ops:install --queue          # just Solid Queue
bin/rails generate solid_ops:install --queue --cache   # Queue + Cache
```

The generator will:
1. Create `config/initializers/solid_ops.rb` with all configuration options
2. Mount the engine at `/solid_ops` in your routes
3. Add selected Solid gems to your `Gemfile` and run their installers
4. Configure `development.rb` and `test.rb` with `connects_to` for Solid Queue & Cache
5. Configure `cable.yml` to use `solid_cable` adapter in development/test
6. Print `database.yml` changes you need to apply (see below)

### Database setup

The Solid gem installers only configure `database.yml` for **production**. You need to update
your `development` and `test` sections to use multi-database so the Solid tables have their
own SQLite files.

Replace your `development:` and `test:` sections in `config/database.yml`.

**SQLite:**

```yaml
development:
  primary:
    <<: *default
    database: storage/development.sqlite3
  queue:
    <<: *default
    database: storage/development_queue.sqlite3
    migrations_paths: db/queue_migrate
  cache:
    <<: *default
    database: storage/development_cache.sqlite3
    migrations_paths: db/cache_migrate
  cable:
    <<: *default
    database: storage/development_cable.sqlite3
    migrations_paths: db/cable_migrate
```

**PostgreSQL:**

```yaml
development:
  primary:
    <<: *default
    database: myapp_development
  queue:
    <<: *default
    database: myapp_development_queue
    migrations_paths: db/queue_migrate
  cache:
    <<: *default
    database: myapp_development_cache
    migrations_paths: db/cache_migrate
  cable:
    <<: *default
    database: myapp_development_cable
    migrations_paths: db/cable_migrate
```

**MySQL:**

```yaml
development:
  primary:
    <<: *default
    database: myapp_development
  queue:
    <<: *default
    database: myapp_development_queue
    migrations_paths: db/queue_migrate
  cache:
    <<: *default
    database: myapp_development_cache
    migrations_paths: db/cache_migrate
  cable:
    <<: *default
    database: myapp_development_cable
    migrations_paths: db/cable_migrate
```

Apply the same pattern for `test:`. Only include the `queue:`, `cache:`, and/or `cable:` entries for the components you installed.

Then create and prepare all databases:

```bash
bin/rails db:prepare
```

### Upgrading from 0.2

```bash
bin/rails solid_ops:install:migrations
bin/rails db:migrate
bin/rails solid_ops:redact_arguments
```

The last command removes arguments that 0.2 recorded for jobs with `log_arguments = false`.

If migrating stops with "table solid_ops_events already exists", delete the old copy in `db/migrate` whose name ends in `create_solid_ops_events.solid_ops.rb`, then run the commands again. No events are lost.

The dashboard now answers 401 outside development and test until you set `auth_check`, or `allow_unauthenticated` if the route itself is protected.

## Job Features

### Unique jobs

Keeps at most one pending job per key. The key is free again as soon as the job starts, so work that arrives while it runs is not lost.

```ruby
class SyncAccountJob < ApplicationJob
  include SolidOps::Unique
  unique_for 30.minutes, key: ->(account, **) { account.id }

  def perform(account, full: false)
  end
end
```

A duplicate `perform_later` returns `false`. The time limit frees the key if a job is deleted before it runs, so make it longer than the job can wait in its queue. `perform_all_later` skips Active Job callbacks, so it skips this check too.

### Status and progress

```ruby
class ImportJob < ApplicationJob
  include SolidOps::Trackable

  def perform(rows)
    rows.each.with_index(1) { |row, i| progress.at(i, total: rows.size, message: row.name) }
  end
end

status = SolidOps.status(job.job_id)
status.state   # queued, working, completed or failed
status.percent # 0 to 100, or nil without a total
```

Each `progress.at` is one database write, so report every hundred rows rather than every row in a tight loop.

### Current attributes

Solid Queue runs a job without the `Current` values of the request that enqueued it. Name the classes to carry over, and each job, retries included, sees the values again:

```ruby
SolidOps.configure { |config| config.current_attributes = ["Current"] }
```

The values are stored with the job, so they must be types that Active Job can serialize, and not secrets. Records are stored as references.

### Moving from Sidekiq

[Switching from Sidekiq](docs/switching_from_sidekiq.md) goes through the whole move, one step at a time.

List what has to change, with file, line and replacement:

```bash
bin/rails solid_ops:sidekiq_scan
```

`SolidOps::SidekiqCompat` lets call sites stay as they are:

```ruby
class ReportJob < ApplicationJob
  include SolidOps::SidekiqCompat
  sidekiq_options queue: "reports", retry: 5

  sidekiq_retry_in { |count, error| 10 * (count + 1) }
  sidekiq_retries_exhausted { |job, error| Alert.raise_for(job["args"], error) }

  def perform(id)
  end
end
```

* Calls: `perform_async`, `perform_in`, `perform_at`, `perform_bulk`, `perform_inline`, `perform_sync`, and `set(queue:, wait:, wait_until:, priority:)` before any of them.
* Options: `queue`, `retry`, `dead` and `backtrace`. It raises on any other option instead of ignoring it.
* Retries: 25 without a `retry` option, with Sidekiq's waits.
* Arguments: symbols become strings, as in Sidekiq.

Jobs already in Redis stay there: run both systems until the Sidekiq queues and retries are empty. A class with `SolidOps::SidekiqCompat` still runs in a Sidekiq process.

## Health probe

`GET /solid_ops/health` answers 200 when a worker and a dispatcher are alive, and 503 with the names of the failed checks when not. It does not use `auth_check`. Set `health_max_latency` to fail also when the oldest ready job has waited too long. Use it for alerts and for readiness of the job system. Do not use it as the liveness check of your web servers, because a stopped worker would then restart them. `bin/rails solid_ops:health` does the same check on the command line.

## Configuration

All options are documented in the generated initializer (`config/initializers/solid_ops.rb`):

```ruby
SolidOps.configure do |config|
  # Enable/disable event capture
  config.enabled = true

  # Sampling rate: 1.0 = everything, 0.1 = 10%
  config.sample_rate = 1.0

  # Auto-purge events older than this
  config.retention_period = 7.days

  # Maximum metadata payload size before truncation
  config.max_payload_bytes = 10_000

  # Strip sensitive data from metadata before storage
  config.redactor = ->(meta) { meta.except(:password, :token, :secret) }

  # Multi-tenant support
  config.tenant_resolver = ->(request) { request.subdomain }

  # Track which user triggered each event
  config.actor_resolver = ->(request) { request.env["warden"]&.user&.id }

  # Restrict access to the dashboard. Required outside development and test
  config.auth_check = ->(controller) { controller.current_user&.admin? }

  # Seconds between background writes of captured events
  config.flush_interval = 2

  # Fail the health probe when the oldest ready job has waited longer
  config.health_max_latency = 5.minutes

  # Seconds between updates of an open dashboard page, nil for none
  config.live_interval = 5

  # Show the lines of your code around an error
  config.show_source = true
end
```

### Authentication

Without an `auth_check` the dashboard is open in development and test, and answers 401 everywhere else. If the route itself is protected, for example inside Devise's `authenticate` block, set `config.allow_unauthenticated = true`.

Use `auth_check` to restrict access:

```ruby
# Devise admin check
config.auth_check = ->(controller) { controller.current_user&.admin? }

# Basic HTTP auth
config.auth_check = ->(controller) {
  controller.authenticate_or_request_with_http_basic do |user, pass|
    user == "admin" && pass == Rails.application.credentials.solid_ops_password
  end
}
```

To let some people look but not change, add a rule. Buttons that the rule refuses are hidden, and the request is answered with 403:

```ruby
SolidOps.extensions.permit do |controller, action|
  controller.current_user.admin? || action.name.start_with?("retry")
end
```

### Extending the dashboard

```ruby
SolidOps.extensions.nav_item(label: "Imports", path: ->(view) { view.main_app.imports_path }, count: ->(_) { Import.stuck.count })

# Adds to the list that opens the overview
SolidOps.extensions.attention do |view|
  Import.stuck.map do |import|
    { tone: "bad", figure: import.age, title: "#{import.name} is stuck", label: "Open", path: view.main_app.import_path(import) }
  end
end
```

Both blocks run often, so keep them cheap: a `count` on every page, `attention` each time that an open overview updates.

### Automatic Purging

Old events are not purged automatically. Set up a recurring job or cron:

```ruby
# In config/recurring.yml (Solid Queue)
solid_ops_purge:
  class: SolidOps::PurgeJob
  schedule: every day at 3am

# Or via rake
# crontab: 0 3 * * * cd /app && bin/rails solid_ops:purge
```

## Production Notes

- **Authentication**: closed outside development and test until you set `auth_check`.
- **Live pages**: an open page asks for its live parts every `live_interval` seconds, and less often when the answer is slow. Pages in a hidden tab do not ask. The overview draws at most 500 running jobs.
- **Source code**: with `show_source` the dashboard shows lines of files under `app` and `lib` to everyone that `auth_check` lets in.
- **Bulk operations** — `Retry All` processes failed jobs in batches of 100. `Clear All` (cache) deletes in batches of 1,000. Neither locks the table for the full duration.
- **Availability checks** — `solid_queue_available?`, `solid_cache_available?`, and `solid_cable_available?` are memoized per-process (one schema query at boot, not per request).
- **Event recording**: events are buffered in memory and written in bulk by a background thread on its own connection, every `flush_interval` seconds. Requests do not wait for it, and a failure is logged rather than raised. Events still in memory are lost if the process is killed.
- **Large tables**: list pages stop counting at 10,000 rows. Text search in the job browser scans the jobs table, so combine it with a state or a queue when you keep millions of finished jobs.
- **Assets**: the engine serves its own CSS and JavaScript, so it works with Propshaft, Sprockets or neither. Both are same origin files, so a strict content security policy allows them.

## Requirements

- **Ruby** >= 3.2
- **Rails** >= 7.1
- At least one of: `solid_queue`, `solid_cache`, `solid_cable`

SolidOps gracefully handles missing Solid components — pages for unconfigured components show a clear message instead of erroring.

## Routes

The engine mounts at `/solid_ops` by default. Available pages:

| Path | Description |
|------|-------------|
| `/solid_ops` | What needs you, queues right now, recent history |
| `/solid_ops/dashboard/jobs` | Job event analytics |
| `/solid_ops/dashboard/cache` | Cache hit/miss analytics |
| `/solid_ops/dashboard/cable` | Cable broadcast analytics |
| `/solid_ops/events` | Event explorer with filtering |
| `/solid_ops/queues` | Queue management (pause/resume) |
| `/solid_ops/jobs` | Jobs by state, with search and bulk actions |
| `/solid_ops/jobs/errors` | Failed jobs grouped by cause |
| `/solid_ops/batches` | Batches and their progress |
| `/solid_ops/health` | Health probe (JSON) |
| `/solid_ops/processes` | Active workers & supervisors |
| `/solid_ops/recurring-tasks` | Recurring tasks: run, add, remove |
| `/solid_ops/cache` | Cache entry browser |
| `/solid_ops/channels` | Cable channel browser |

## Development

```bash
git clone https://github.com/h0m1c1de/solid_ops.git
cd solid_ops
bin/setup
rake spec
```

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/h0m1c1de/solid_ops. This project is intended to be a safe, welcoming space for collaboration, and contributors are expected to adhere to the [code of conduct](CODE_OF_CONDUCT.md).

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
