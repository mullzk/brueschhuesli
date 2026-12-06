# frozen_string_literal: true

class LocalLoginsController < ApplicationController
  allow_unauthenticated_access only: %i[show create]
  before_action :set_house_user
  rate_limit to: 10, within: 3.minutes, only: :create, name: "address",
             store: Rails.configuration.x.security_store, with: -> { reject_throttled_attempt }

  def show
  end

  def create
    throttle = LoginThrottle.new(@house_user)
    return reject_throttled_attempt if throttle.blocked?

    if @house_user.authenticate_including_legacy(params[:password])
      throttle.reset
      start_new_session_for(@house_user)
      redirect_to root_path
    else
      throttle.record_failure
      flash.now[:notice] = "Ungültiger Haus-Code"
      render :show, status: :unprocessable_content
    end
  end

  private

  def set_house_user
    @house_user = User.shared_account.find_by!(name: params.expect(:name))
  end

  def reject_throttled_attempt
    flash.now[:notice] = "Zu viele Anmeldeversuche. Bitte warte einen Moment und versuche es dann erneut."
    render :show, status: :too_many_requests
  end
end
