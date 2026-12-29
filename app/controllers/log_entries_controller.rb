# frozen_string_literal: true

class LogEntriesController < ApplicationController
  include LogbookRendering

  # Declared before the rate limit, so that only entries worth saving count.
  before_action :set_new_entry, :reject_invalid_entry, only: :create

  rate_limit to: 20, within: 20.minutes, only: :create, by: -> { current_user.id }, name: "login",
             store: Rails.configuration.x.security_store, with: -> { reject_throttled_entry }

  before_action :set_log_entry, only: %i[edit update destroy]

  def index
    render_logbook page: LogbookPage.new(params[:page].to_s.to_i)
  end

  def edit
    @edited_entry = @log_entry
    @page = LogbookPage.containing(@log_entry)
    render :index
  end

  def create
    was_closed = !logbook_sidebar.open?
    @new_entry.save!
    keep_logbook_closed_after(@new_entry.id) if was_closed
    redirect_to_logbook page: LogbookPage.new(1)
  end

  def update
    if @log_entry.update(params.expect(log_entry: %i[text kind]))
      redirect_to_logbook page: LogbookPage.containing(@log_entry)
    else
      @edited_entry = @log_entry
      @page = LogbookPage.containing(@log_entry)
      render :index, status: :unprocessable_content
    end
  end

  def destroy
    page_number = LogbookPage.containing(@log_entry).number
    @log_entry.destroy
    redirect_to_logbook page: LogbookPage.new(page_number)
  end

  private

  def set_log_entry
    @log_entry = LogEntry.find(params.expect(:id))
  end

  def set_new_entry
    @new_entry = LogEntry.new(params.expect(log_entry: %i[text kind author_name]))
    @new_entry.user = current_user
    @new_entry.author_name = current_user.name unless current_user.shared_account?
  end

  def reject_invalid_entry
    render_logbook page: LogbookPage.new(1), status: :unprocessable_content if @new_entry.invalid?
  end

  def reject_throttled_entry
    @new_entry.errors.add(:base, "Zu viele neue Einträge in kurzer Zeit. Bitte später erneut versuchen.")
    render_logbook page: LogbookPage.new(1), status: :too_many_requests
  end
end
