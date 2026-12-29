# frozen_string_literal: true

# Entries are written and checked off on the logbook page and in the calendar's
# sidebar; the requesting frame decides which of the two is answered.
module LogbookRendering
  extend ActiveSupport::Concern

  included do
    # Calendars stay open for days, so an entry may have been deleted meanwhile.
    rescue_from ActiveRecord::RecordNotFound do
      redirect_to_logbook page: LogbookPage.new(1)
    end
  end

  private

  def in_sidebar?
    turbo_frame_request_id == LogbookSidebar::FRAME_ID
  end

  def render_logbook(page:, status: :ok)
    if in_sidebar?
      @sidebar = logbook_sidebar
      render "logbook_sidebars/show", layout: false, status: status
    else
      @page = page
      render "log_entries/index", status: status
    end
  end

  def redirect_to_logbook(page:)
    page_param = page.number if page.newer
    redirect_to in_sidebar? ? logbook_sidebar_path : log_entries_path(page: page_param), status: :see_other
  end
end
