## [Unreleased]

## [1.2.0] - 2026-12-25

The dashboard has a new design, for phones and wide screens, in light and dark. There is no new migration.

**Check this first:** the dashboard now shows lines of your source code around an error to everyone that `auth_check` lets in. Set `config.show_source = false` if they should not see it.

### Changed

- The overview opens with what needs a person: errors of the last hour by cause, jobs that run far longer than usual, paused queues with jobs waiting, and dead workers. Below that, each queue shows its waiting and running jobs
- The errors page shows one cause at a time, with the code that raised it and when it happened. Retry one job first; the page follows it and then offers the rest
- Running, failed and all jobs are one page with tabs, search and a panel for a single job. `/jobs/running`, `/jobs/failed` and `/queues/:id` redirect there
- Errors whose messages differ only in words with digits, such as request ids, count as one cause
- Actions ask for confirmation on the page and not in a browser dialog

### Added

- Open pages update themselves every 5 seconds, unless you are typing, selecting or checking something. Set `config.live_interval` to another number, or to nil to turn it off
- The errors and job pages show the lines of your code around the failure. Only files under `app` and `lib` are read. Set `config.show_source = false` to turn it off
- Check jobs in the list to retry or discard just those
- Press `/` to search and Escape to close a job
- `SolidOps.extensions.attention` adds to the list on the overview, and `nav_item` takes a `count`

## [1.1.0] - 2026-12-25

A real switch from Sidekiq and a load test with 3.8 million jobs and 6 million events led to this version. There is no new migration.

**Check this first:** a class that includes `SolidOps::SidekiqCompat` and sets no `retry` option now retries 25 times, as in Sidekiq. In 1.0.0 it did not retry at all. Set `sidekiq_options retry: false` where a job must not run twice.

### Changed

- `perform_async`, `perform_in`, `perform_bulk` and `perform_inline` turn symbols and symbol keys in their arguments into strings, as Sidekiq does. `perform_later` does not
- `perform_inline` raises the error of a failed job instead of enqueuing a retry
- "Retry all", "Discard all" and the bulk actions stop after 10 seconds or 10,000 jobs and say when more remain, so they no longer outlast the timeout of a web server
- Purging deletes in batches of 5,000 rows instead of one long statement
- The recorder writes early when a burst fills its buffer, and logs how many rows it had to drop
- `SolidOps::Event.job_events`, `.cache_events` and `.cable_events` cover the event types that SolidOps records, and no longer every type with that prefix

### Added

- A guide for [switching from Sidekiq](docs/switching_from_sidekiq.md)
- `config.current_attributes` carries `Current` values, such as the tenant, into jobs and their retries
- `SolidOps::SidekiqCompat` supports `sidekiq_retry_in`, `sidekiq_retries_exhausted`, `perform_sync`, `set(...)` followed by any `perform_` method, and the options `dead` and `backtrace`
- `bin/rails solid_ops:sidekiq_scan` finds middleware classes, Current attributes, test helpers, process files and every other mention of Sidekiq

### Fixed

- A retry keeps the correlation id, tenant and actor of the first attempt, so its events stay together
- A Sidekiq process can run the jobs left in Redis for a class that includes `SolidOps::SidekiqCompat`. In 1.0.0 they failed with "undefined method jid="
- `sidekiq_options retry: false` was ignored when a parent class retried
- `SolidOps::SidekiqCompat` retried errors that `ApplicationJob` discards with `discard_on`
- The installer set Solid Queue as the adapter of the test environment, which made `assert_enqueued_jobs`, `have_enqueued_job` and `assert_enqueued_emails` raise. It now sets the test adapter. If you installed 1.0.0 or earlier, change `queue_adapter` to `:test` in `config/environments/test.rb`
- The job activity page stopped counting at 100,000 events
- "Clear finished jobs" reported every finished job as cleared, although it only deletes those past the retention period
- The cache, cable, queue, channel and job pages are faster on large tables: they ran some queries twice, sorted without an index, and the cache page loaded every cached value it listed
- Searching for a job id uses the index
- Page counts were too low on lists that select columns which can be empty

## [1.0.0] - 2026-12-24

The same code as 1.0.0.rc1. Everything new since 0.2.1 is listed under 1.0.0.rc1 below.

### Changed

- The README explains how to upgrade an app that 0.2 left with "table solid_ops_events already exists"

## [1.0.0.rc1] - 2026-12-24

### Breaking

- Without an `auth_check` the dashboard answers 401 outside development and test. Set `auth_check`, or `allow_unauthenticated` if the route is protected
- There are new tables: run `bin/rails solid_ops:install:migrations` and `bin/rails db:migrate`

### Security

- Events no longer record the arguments of jobs that set `log_arguments = false`. All earlier versions did. Run `bin/rails solid_ops:redact_arguments` once to remove what they recorded; it finds jobs by their class, so delete the events of classes that were renamed or removed yourself

### Added

- Job browser with filters, search and bulk actions, and error groups
- Failure history that keeps every failed attempt
- `SolidOps::Unique` for unique pending jobs, `SolidOps::Trackable` for status and progress
- `SolidOps::SidekiqCompat` and `bin/rails solid_ops:sidekiq_scan` for a move from Sidekiq
- Batch pages, and run now, add and remove for recurring tasks
- Health probe at `/health` and `bin/rails solid_ops:health`
- `SolidOps.extensions` for navigation items, dashboard panels and authorization of changes
- `SolidOps.extensions.permit` refuses a change and hides its button, for roles that may not use it
- A navigation item is left out when its path is nil

### Fixed

- The rake tasks no longer run twice for each call
- Installing in a new application no longer fails with "table solid_ops_events already exists", and no longer copies the migrations of other engines
- Failed jobs show their real error instead of "Unknown"
- Scheduled and blocked jobs are no longer shown as ready
- Queues and channels with a dot in their name have working pages
- Running jobs can no longer be deleted

- Installing on MySQL 8 no longer fails: the events migration does not set a default on a JSON column
- The job and cache dashboards no longer return a 500 error on PostgreSQL
- Failed job and cache hit counts are now correct on MySQL
- Delayed jobs (`set(wait:)`, `set(wait_until:)`) and `perform_all_later` are now recorded as enqueue events
- Calling `SolidOps::Subscribers.install!` twice no longer records every event twice
- Event names longer than 255 characters are shortened instead of being rejected by MySQL
- The gem no longer packages `.DS_Store` and `log/test.log`

### Changed

- New dashboard design with dark mode, charts and keyboard access; Tailwind and Google Fonts are gone, and the engine serves its own files
- Events are written in bulk from a background thread, so requests and jobs do not wait for them
- The installer asks about Solid components only when one is missing

- Specs run against the schemas shipped by Solid Queue, Solid Cache and Solid Cable; set `DATABASE_URL` to run them on PostgreSQL or MySQL

## [0.2.1] - 2026-03-30

- Updated Rails and supporting gem dependencies
- Updated GitHub Actions workflow dependencies for CI and release automation

## [0.2.0] - 2026-02-26

- Added install generator test suite
- Linter fixes

## [0.1.0] - 2026-02-24

- Initial release
