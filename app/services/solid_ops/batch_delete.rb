# frozen_string_literal: true

module SolidOps
  # Deletes a scope in small transactions, so a table with millions of rows is
  # not locked, or its log filled, by one long statement.
  class BatchDelete
    BATCH_SIZE = 5_000

    # Number of rows deleted. With a time limit some rows can remain.
    def self.call(scope, time_limit: nil)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + time_limit if time_limit
      total = 0

      loop do
        deleted = scope.limit(BATCH_SIZE).delete_all
        total += deleted
        break if deleted < BATCH_SIZE
        break if deadline && Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
      end
      total
    end
  end
end
