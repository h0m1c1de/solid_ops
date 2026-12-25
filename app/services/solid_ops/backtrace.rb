# frozen_string_literal: true

module SolidOps
  # Finds the line of the application that raised an error, and the code around it.
  class Backtrace
    # Only code, never configuration or credentials.
    SOURCE_DIRECTORIES = %w[app lib].freeze
    SOURCE_EXTENSIONS = %w[.rb .erb .haml .slim .rake .jbuilder].freeze
    CONTEXT = 3
    MAX_FILE_BYTES = 1.megabyte

    Line = Data.define(:number, :text, :raised)

    attr_reader :lines

    def initialize(lines, root: Rails.root)
      @lines = Array(lines).flat_map { |line| line.to_s.split("\n") }
      @root = root.to_s
    end

    # Such as "app/jobs/charge_job.rb:14", or nil when no line is the application's.
    def location
      "#{frame[:file]}:#{frame[:number]}" if frame
    end

    # The lines around the failure as the file is now. Empty when it cannot be read.
    def excerpt
      return [] unless frame && SolidOps.configuration.show_source && readable?

      number = frame[:number]
      first = [number - CONTEXT, 1].max
      source = File.foreach(path, encoding: "UTF-8").lazy.drop(first - 1).first(number + CONTEXT - first + 1)
      return [] if source.size <= number - first # The file has changed and is shorter now

      source.each_with_index.map { |text, index| Line.new(number: first + index, text: text.chomp.scrub, raised: first + index == number) }
    rescue SystemCallError
      []
    end

    private

    def frame
      return @frame if defined?(@frame)

      @frame = @lines.lazy.filter_map { |line| parse(line) }.first
    end

    def parse(line)
      match = line.delete_prefix("#{@root}/").match(%r{\A((?:#{SOURCE_DIRECTORIES.join("|")})/[^:]+):(\d+)})
      { file: match[1], number: match[2].to_i } if match
    end

    def path
      File.join(@root, frame[:file])
    end

    # A symbolic link or dots must not lead out of the source directories.
    def readable?
      real = File.realpath(path)
      SOURCE_EXTENSIONS.include?(File.extname(real)) && File.size(real) <= MAX_FILE_BYTES &&
        SOURCE_DIRECTORIES.any? { |directory| real.start_with?("#{File.realpath(@root)}/#{directory}/") }
    rescue SystemCallError
      false
    end
  end
end
