# frozen_string_literal: true

class LogbookSidebar
  FRAME_ID = "logbook_sidebar"

  attr_reader :newest_id, :entries, :next_visit

  def initialize(user:, seen_id:)
    @user = user
    @seen_id = seen_id
    # Read before the entries: one written in between then counts as unseen
    # instead of being marked as seen without ever having been shown.
    @newest_id = LogEntry.maximum(:id).to_i
    @entries = LogEntry.current.to_a
    @next_visit = Reservation.next_visit
  end

  def open?
    @seen_id.nil? || entries.any? { |entry| entry.id > @seen_id && !own?(entry) }
  end

  def next_visit_is_own?
    next_visit&.user_id == @user.id
  end

  private

  # Several people share the house login, so its user does not tell whose entry it is.
  def own?(entry)
    !@user.shared_account? && entry.user_id == @user.id
  end
end
