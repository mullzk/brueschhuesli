# frozen_string_literal: true

class LogbookSidebarsController < ApplicationController
  def show
    @sidebar = logbook_sidebar
    render layout: false
  end

  def update
    keep_logbook_closed_after(params.expect(:seen_id).to_i)
    head :no_content
  end
end
