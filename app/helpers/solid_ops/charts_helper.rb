# frozen_string_literal: true

module SolidOps
  # Drawings as SVG attributes. Inline styles would break a strict content security policy.
  module ChartsHelper
    BLOCK_ROWS = 4
    BLOCK_SIZE = 10
    BLOCK_COLUMNS = 40

    # Jobs that one block stands for, so that the longest line still fits.
    def block_unit(longest)
      capacity = BLOCK_ROWS * BLOCK_COLUMNS
      unit = 1
      unit *= 10 while longest > unit * capacity
      unit
    end

    # Waiting jobs as blocks that queue up from the right.
    def queue_blocks(count, unit)
      blocks = [(count.to_f / unit).ceil, BLOCK_ROWS * BLOCK_COLUMNS].min
      return if blocks.zero?

      columns = (blocks.to_f / BLOCK_ROWS).ceil
      width = columns * BLOCK_SIZE
      height = BLOCK_ROWS * BLOCK_SIZE
      edge = BLOCK_SIZE - 2
      path = Array.new(blocks) do |index|
        x = width - (((index / BLOCK_ROWS) + 1) * BLOCK_SIZE) + 2
        y = height - (((index % BLOCK_ROWS) + 1) * BLOCK_SIZE) + 2
        "M#{x} #{y}h#{edge}v#{edge}h-#{edge}z"
      end
      tag.svg(tag.path(d: path.join), class: "blocks", viewBox: "0 0 #{width} #{height}", width: width, height: height, "aria-hidden": "true")
    end

    # Time so far, with a mark where the job normally ends.
    def overrun_bar(slow)
      mark = (slow.usual * 100 / slow.elapsed).round(2)
      tag.svg(class: "overrun", viewBox: "0 0 100 10", preserveAspectRatio: "none", role: "img",
              "aria-label": "#{brief_duration(slow.elapsed)} so far, #{format_duration(slow.usual * 1000)} is usual") do
        tag.rect(width: 100, height: 10) + tag.line(x1: mark, x2: mark, y1: 0, y2: 10)
      end
    end
  end
end
