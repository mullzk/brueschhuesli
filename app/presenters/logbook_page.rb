# frozen_string_literal: true

class LogbookPage
  PER_PAGE = 40

  attr_reader :number

  def self.open_actions_first
    LogEntry.order(Arel.sql("(log_entries.kind = 'action' AND log_entries.done_at IS NULL) DESC")).newest_first
  end

  def self.containing(entry)
    preceding_entries = open_actions_first.pluck(:id).index(entry.id).to_i
    new(preceding_entries.div(PER_PAGE) + 1)
  end

  def initialize(number)
    @last_number = [ LogEntry.count.fdiv(PER_PAGE).ceil, 1 ].max
    @number = number.clamp(1, @last_number)
  end

  def entries
    self.class.open_actions_first.offset((number - 1) * PER_PAGE).limit(PER_PAGE)
  end

  def newer
    number - 1 if number > 1
  end

  def older
    number + 1 if number < @last_number
  end
end
