# frozen_string_literal: true

class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]
  rate_limit to: 10, within: 3.minutes, only: :create, name: "address",
             store: Rails.configuration.x.security_store, with: -> { reject_throttled_attempt }

  def new
  end

  def create
    user = User.find_by_login(params[:name])
    throttle = LoginThrottle.new(user) if user
    return reject_throttled_attempt if throttle&.blocked?

    if user&.authenticate_including_legacy(params[:password])
      throttle.reset
      start_new_session_for(user)
      redirect_to root_path
    else
      throttle&.record_failure
      flash.now[:notice] = "Ungültige Benutzer/Passwort Kombination"
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    terminate_session
    flash[:notice] = "Logged out"
    redirect_to new_session_path
  end

  private

  def reject_throttled_attempt
    flash.now[:notice] = "Zu viele Anmeldeversuche. Bitte warte einen Moment und versuche es dann erneut."
    render :new, status: :too_many_requests
  end
end
