## [Unreleased]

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
