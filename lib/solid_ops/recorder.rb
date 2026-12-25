# frozen_string_literal: true

module SolidOps
  # Buffers rows in memory and writes them in bulk from a background thread.
  # Requests and jobs never wait for our inserts, and because the thread has its
  # own connection, rows survive a rollback in the host application.
  #
  # Rows still in memory are lost if the process is killed.
  class Recorder
    MAX_BUFFER = 10_000
    BATCH_SIZE = 500

    # Rows that wake the writer before its interval ends, so a burst does not
    # fill the buffer.
    EARLY_FLUSH = 2_000

    class << self
      # True on a thread that is writing our own rows, whose notifications must
      # not be recorded again.
      def writing?
        Thread.current[:solid_ops_recording] || false
      end
    end

    attr_reader :dropped

    def initialize
      @mutex = Mutex.new
      @wake = ConditionVariable.new
      @buffer = []
      @dropped = 0
      @reported = 0
    end

    # model_name is a String, so code reloading cannot leave a stale class here.
    def push(model_name, rows)
      return if rows.empty?
      return write(model_name => rows) unless SolidOps.configuration.async_recording

      @mutex.synchronize do
        reset_after_fork
        room = MAX_BUFFER - @buffer.size
        @dropped += [rows.size - room, 0].max
        rows.first([room, 0].max).each { |row| @buffer << [model_name, row] }
        start_thread
        @wake.signal if @buffer.size >= EARLY_FLUSH
      end
    end

    def flush
      pending = @mutex.synchronize do
        reset_after_fork
        @buffer.tap { @buffer = [] }
      end

      report_dropped
      write(pending.group_by(&:first).transform_values { |pairs| pairs.map(&:last) })
    end

    private

    def write(rows_by_model)
      previous = Thread.current[:solid_ops_recording]
      Thread.current[:solid_ops_recording] = true

      rows_by_model.each do |model_name, rows|
        rows.each_slice(BATCH_SIZE) { |slice| insert(model_name, slice) }
      end
    ensure
      Thread.current[:solid_ops_recording] = previous
    end

    def report_dropped
      lost = @dropped - @reported
      return unless lost.positive?

      @reported += lost
      Rails.logger&.warn("[SolidOps] Dropped #{lost} rows that arrived faster than they could be written. Lower sample_rate to record fewer.")
    end

    # A recording failure must never reach the host application.
    def insert(model_name, rows)
      model = model_name.constantize
      model.connection_pool.with_connection { model.insert_all!(rows) }
    rescue StandardError => e
      Rails.logger&.warn("[SolidOps] Failed to record #{rows.size} rows: #{e.class}: #{e.message}")
    end

    # A forked child inherits rows that the parent will write, and a dead thread.
    def reset_after_fork
      return if @pid == Process.pid

      @buffer = [] if @pid
      @pid = Process.pid
      @thread = nil
      @wake = ConditionVariable.new
      at_exit { flush }
    end

    def start_thread
      return if @thread&.alive?

      @thread = Thread.new do
        Thread.current.name = "solid_ops_recorder"
        loop do
          wait_for_rows
          flush
        end
      end
      @thread.report_on_exception = false
    end

    def wait_for_rows
      @mutex.synchronize do
        @wake.wait(@mutex, SolidOps.configuration.flush_interval) if @buffer.size < EARLY_FLUSH
      end
    end
  end
end
