# frozen_string_literal: true

module LogEntries
  class CompletionsController < ApplicationController
    include LogbookRendering

    before_action :set_log_entry

    def create
      current_page = LogbookPage.containing(@log_entry)
      @log_entry.complete(by: current_user.logbook_name || current_user.role_label)
      redirect_to_logbook page: current_page
    end

    def destroy
      current_page = LogbookPage.containing(@log_entry)
      @log_entry.reopen
      redirect_to_logbook page: current_page
    end

    private

    def set_log_entry
      @log_entry = LogEntry.find(params.expect(:log_entry_id))
    end
  end
end
