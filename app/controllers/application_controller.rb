# frozen_string_literal: true

class ApplicationController < ActionController::Base
  include Authentication
  include Authorization
  include LogbookVisibility

  layout "reservation"

  before_action do
    Current.request_host = request.host_with_port
    Current.request_protocol = request.protocol
  end

  protect_from_forgery # See ActionController::RequestForgeryProtection for details
end
