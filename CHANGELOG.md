## [Unreleased]

### Fixed

- Installing on MySQL 8 no longer fails: the events migration does not set a default on a JSON column
- The job and cache dashboards no longer return a 500 error on PostgreSQL
- Failed job and cache hit counts are now correct on MySQL
- Delayed jobs (`set(wait:)`, `set(wait_until:)`) and `perform_all_later` are now recorded as enqueue events
- Calling `SolidOps::Subscribers.install!` twice no longer records every event twice
- Event names longer than 255 characters are shortened instead of being rejected by MySQL
- The gem no longer packages `.DS_Store` and `log/test.log`

### Changed

- Specs run against the schemas shipped by Solid Queue, Solid Cache and Solid Cable; set `DATABASE_URL` to run them on PostgreSQL or MySQL

## [0.2.1] - 2026-03-30

- Updated Rails and supporting gem dependencies
- Updated GitHub Actions workflow dependencies for CI and release automation

## [0.2.0] - 2026-02-26

- Added install generator test suite
- Linter fixes

## [0.1.0] - 2026-02-24

- Initial release
