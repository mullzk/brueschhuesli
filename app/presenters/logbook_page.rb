# frozen_string_literal: true

class LogbookPage
  PER_PAGE = 40

  attr_reader :number

  def self.containing(entry)
    newer_entries = LogEntry.newest_first.pluck(:id).index(entry.id).to_i
    new(newer_entries.div(PER_PAGE) + 1)
  end

  def initialize(number)
    @last_number = [ LogEntry.count.fdiv(PER_PAGE).ceil, 1 ].max
    @number = number.clamp(1, @last_number)
  end

  def entries
    LogEntry.newest_first.offset((number - 1) * PER_PAGE).limit(PER_PAGE)
  end

  def newer
    number - 1 if number > 1
  end

  def older
    number + 1 if number < @last_number
  end
end
