# Switching from Sidekiq

This guide was written while moving a sample shop from Sidekiq 7.3 to Solid Queue 1.7 on Rails 8.1 and PostgreSQL. The shop had 12 workers and used sidekiq-cron, sidekiq-unique-jobs, sidekiq-batch and sidekiq-status. The same script enqueued the same work before and after the move, and the results matched: the same orders paid, the same jobs failed, after the same number of attempts.

You need a version of solid_ops later than 1.0.0. That version had gaps which the move uncovered; the [changelog](../CHANGELOG.md) lists them.

The plan is to run both systems side by side, move one class at a time, let Redis run empty, and only then remove Sidekiq.

## 1. Install next to Sidekiq

```bash
bundle add solid_ops
bin/rails generate solid_ops:install --queue
```

Change `config/database.yml` as the installer prints, then run `bin/rails db:prepare`. Leave the Sidekiq gems in place.

The installer sets Solid Queue as the Active Job adapter in development and production, so your mailers (`deliver_later`) move with this step. If you want them to stay on Sidekiq for now, keep `config.active_job.queue_adapter = :sidekiq` and set `self.queue_adapter = :solid_queue` in each class that you move.

## 2. List the work

```bash
bin/rails solid_ops:sidekiq_scan
```

It prints every use of Sidekiq with its file, its line and what replaces it. Run it again whenever you like. When it says "Nothing left to change", you are done.

## 3. Move a class

Change the first two lines and keep the rest:

```ruby
# Before
class PaymentWorker
  include Sidekiq::Job

# After
class PaymentWorker < ApplicationJob
  include SolidOps::SidekiqCompat
```

If your workers share a base class, change only the base class.

These need no edit, neither in the class nor where it is called:

* `perform_async`, `perform_in`, `perform_at`, `perform_bulk`, `perform_inline`, `perform_sync`
* `set(queue: "low").perform_in(...)`
* `sidekiq_options` with `queue`, `retry`, `dead` and `backtrace`
* `sidekiq_retry_in`, including `:kill` and `:discard`, and `sidekiq_retries_exhausted`
* `jid` and `logger`

Any other option raises an error when the class loads. Run `bin/rails zeitwerk:check` to load them all.

### What differs

* **Job ids are longer.** A `jid` has 24 characters and an Active Job id has 36. Check the length of columns that store it.
* **`retry: false` keeps the failed job.** Sidekiq drops it. Here it appears under failed jobs, where you can retry or discard it.
* **A discarded job counts as completed in a batch.** This applies to `dead: false` and to `:discard`.
* **The hash given to retry blocks is smaller.** It has `class`, `args`, `jid`, `queue`, `retry`, `retry_count`, `error_class` and `error_message`.
* **A specific `retry_on` or `discard_on` in `ApplicationJob` still applies**, before the Sidekiq rules.

## 4. Replace the add ons

### Unique jobs

sidekiq-unique-jobs has several locks. Pick by when the lock ends:

| Sidekiq | Here |
|---|---|
| `lock: :until_executing` | `include SolidOps::Unique` and `unique_for 10.minutes` |
| `lock: :until_executed` | `limits_concurrency to: 1, key: ->(id) { id }, duration: 10.minutes, on_conflict: :discard` |
| `lock: :while_executing` | `limits_concurrency to: 1, key: ->(id) { id }, duration: 10.minutes` |

With `until_executed`, a change that arrives while the job runs is lost. `SolidOps::Unique` frees the key when the job starts, so the change gets its own job. That is usually what a sync job needs.

`limits_concurrency` is part of Solid Queue. Its limit ends after `duration` even if the job still runs, so choose a duration longer than the job. With `on_conflict: :discard`, `perform_async` returns an id even for a job that Solid Queue discarded, while `SolidOps::Unique` returns `nil` for a duplicate.

### Batches

Callbacks become jobs that read the batch they belong to:

```ruby
class ImportSucceededJob < ApplicationJob
  def perform = Import.finish(batch.metadata["file"], rows: batch.total_jobs)
end

SolidQueue::Batch.enqueue(on_success: ImportSucceededJob, metadata: { file: file }) do
  skus.each { |sku| CatalogRowWorker.perform_async(sku) }
end
```

* `on(:success)` becomes `on_success`, `on(:complete)` becomes `on_finish`, and there is also `on_failure`.
* `status.total` becomes `batch.total_jobs`, and `status.failures` becomes `batch.failed_jobs`.
* Batches need Solid Queue 1.7. If you installed an earlier version, run `bin/rails solid_queue:update` and migrate.
* A batch that finished with a failure stays failed, even when you retry the failed job by hand and it works. `on_success` does not run then.

### Status and progress

Include `SolidOps::Trackable`. `total 4` and `at(1, "part 1")` become `progress.at(1, total: 4, message: "part 1")`. Read it with `SolidOps.status(job_id)`. There is no replacement for `store`; keep such data in your own table.

### Cron

Move `config/schedule.yml` to `config/recurring.yml`. The keys are nearly the same: `cron` becomes `schedule`, and everything sits under the name of the environment.

```yaml
production:
  nightly_digest:
    schedule: "0 2 * * *"
    class: DigestWorker
    queue: low
    args: [daily]
```

**Remove the old schedule from Redis too.** Deleting `schedule.yml` is not enough, because sidekiq-cron keeps its entries in Redis and a Sidekiq process goes on enqueuing them. Every task would run twice.

```bash
bin/rails runner "Sidekiq::Cron::Job.destroy_all!"
```

### Current attributes

Replace `Sidekiq::CurrentAttributes.persist("Current")` in `config/initializers/solid_ops.rb`:

```ruby
config.current_attributes = ["Current"]
```

Do not skip this one if you keep the tenant in `Current`. Without it jobs run, with an empty tenant, and nothing raises.

### Middleware

Server middleware becomes `around_perform` in `ApplicationJob`, and client middleware becomes `around_enqueue`. Death handlers become `after_discard`.

### Queues

Move `config/sidekiq.yml` to `config/queue.yml`:

```yaml
production:
  dispatchers:
    - polling_interval: 1
  workers:
    - queues: [critical, default, low]
      threads: 5
      polling_interval: 0.1
```

Solid Queue has no weights. It takes jobs from the queues in the order listed, so `low` waits as long as there is work in the others. If `low` must always make progress, give it a worker of its own.

### Code that reads Redis

| Sidekiq | Solid Queue |
|---|---|
| `Sidekiq::Queue.new("low").size` | `SolidQueue::Queue.find_by_name("low").size` |
| `Sidekiq::Queue.new("low").latency` | `SolidQueue::Queue.find_by_name("low").latency` |
| `Sidekiq::ScheduledSet.new.find_job(jid)&.delete` | `SolidQueue::Job.scheduled.find_by(active_job_id: jid)&.discard` |
| `Sidekiq::DeadSet.new.size` | `SolidQueue::FailedExecution.count` |

## 5. Move the tests

Set `config.active_job.queue_adapter = :test` in `config/environments/test.rb`. The installer does this unless the file already sets an adapter.

| Sidekiq | Active Job |
|---|---|
| `ReportWorker.jobs.size` | `assert_enqueued_jobs 1, only: ReportWorker` |
| `ReportWorker.drain` | `perform_enqueued_jobs only: ReportWorker` |
| `Sidekiq::Testing.inline! { ReportWorker.perform_async(1) }` | `ReportWorker.perform_inline(1)` |
| `Sidekiq::Worker.clear_all` | not needed; each test starts empty |

Inherit from `ActiveJob::TestCase`, or include `ActiveJob::TestHelper`.

## 6. Deploy and drain

Run `bin/jobs` and keep the Sidekiq process running too. New jobs go to Solid Queue. Sidekiq works off what Redis still holds: a class with `SolidOps::SidekiqCompat` runs in both. Keep the Sidekiq initializer and its middleware until the end, because the old jobs still need them.

Wait until the queues, the retries and the scheduled jobs in the Sidekiq dashboard are all empty.

Jobs that are scheduled weeks ahead would keep you waiting. Move them once every class has been moved and deployed. Stop the Sidekiq process first, so that nothing runs twice, and try it on staging:

```ruby
# bin/rails runner move_scheduled_jobs.rb
[Sidekiq::ScheduledSet.new, Sidekiq::RetrySet.new].each do |set|
  set.each do |job|
    if job.item["wrapped"] # an Active Job, such as deliver_later
      ActiveJob::Base.deserialize(job.args.first).enqueue(wait_until: job.at)
    else
      job.klass.constantize.set(queue: job.queue, wait_until: job.at).perform_async(*job.args)
    end
    job.delete
  end
end
```

A moved retry starts counting its attempts again, and the script does not carry over `Current` values. If your jobs need those, let Sidekiq drain them instead.

## 7. Remove Sidekiq

Remove the gems, `config/initializers/sidekiq.rb`, `config/sidekiq.yml`, the `Sidekiq::Web` route and the Sidekiq line in your process file. Run the scan one last time.

`SolidOps::SidekiqCompat` can stay for as long as you like. To drop it from a class later, use `perform_later`, `queue_as` and `retry_on`.

## Before you decide

Solid Queue stores jobs in a database, so each job costs several writes. If you run thousands of jobs a second, load test with your own jobs first.
