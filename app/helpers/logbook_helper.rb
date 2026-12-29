# frozen_string_literal: true

module LogbookHelper
  OPEN_COUNT_ID = "logbook_open_count"

  def open_log_action_count
    LogEntry.open_actions.count.then { |count| count if count.positive? }
  end

  def logbook_date(time)
    time.in_time_zone(SwissClock::ZONE).strftime("%d.%m.%Y")
  end

  def blank_log_entry
    LogEntry.new(author_name: current_user.logbook_name)
  end

  def log_kind_options
    LogEntry::KIND_LABELS.invert.to_a
  end
end
