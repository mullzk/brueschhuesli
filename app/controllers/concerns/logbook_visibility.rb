# frozen_string_literal: true

module LogbookVisibility
  extend ActiveSupport::Concern

  # Deleted by logbook_sidebar_controller.js when the sidebar is opened, but
  # only written here: Safari drops cookies set by JavaScript after seven days.
  SEEN_COOKIE = :logbook_seen

  private

  def logbook_sidebar
    LogbookSidebar.new(user: current_user, seen_id: cookies[SEEN_COOKIE]&.to_i)
  end

  def keep_logbook_closed_after(entry_id)
    cookies.permanent[SEEN_COOKIE] = { value: entry_id, same_site: :lax }
  end

  def show_logbook_again
    cookies.delete(SEEN_COOKIE)
  end
end
