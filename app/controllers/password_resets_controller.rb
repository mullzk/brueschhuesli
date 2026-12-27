# frozen_string_literal: true

class PasswordResetsController < ApplicationController
  include PasskeyNudging

  MINIMUM_DWELL = 2.seconds

  allow_unauthenticated_access
  before_action :set_user_by_token, only: %i[edit update]
  before_action :drop_suspicious_request, only: :create
  rate_limit to: 3, within: 15.minutes, only: :create, name: "address",
             store: Rails.configuration.x.security_store, with: -> { drop_request(:address_rate_limit) }
  rate_limit to: 3, within: 15.minutes, only: :create, name: "account", by: -> { "user:#{requested_user.id}" },
             if: :requested_user,
             store: Rails.configuration.x.security_store, with: -> { drop_request(:account_rate_limit) }

  def new
    @antibot_stamp = antibot_verifier.generate(Time.current.to_i)
  end

  def edit
  end

  def create
    PasswordsMailer.reset(requested_user).deliver_now if requested_user
    confirm_neutrally
  end

  def update
    @user.assign_attributes(password_params)
    if @user.save(context: :password_reset)
      terminate_session
      @user.sessions.destroy_all
      start_new_session_for(@user)
      flash[:notice] = "Passwort gesetzt."
      redirect_to after_password_change_path(@user)
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  def set_user_by_token
    @user = User.find_by_password_reset_token!(params[:token])
  rescue ActiveSupport::MessageVerifier::InvalidSignature, ActiveRecord::RecordNotFound
    flash[:notice] = "Der Link ist ungültig oder abgelaufen. Fordere bitte einen neuen an."
    redirect_to new_password_reset_path
  end

  def password_params
    params.fetch(:password_reset, {}).permit(:password, :password_confirmation)
  end

  def confirm_neutrally
    flash[:notice] = "Falls ein Konto existiert, haben wir dir eine Mail mit einem Link zum Zurücksetzen geschickt."
    redirect_to new_session_path
  end

  def drop_suspicious_request
    reason = suspicion
    drop_request(reason) if reason
  end

  def drop_request(reason)
    Rails.logger.warn(
      "Password reset request dropped: reason=#{reason} ip=#{request.remote_ip} user_id=#{requested_user&.id}"
    )
    AbuseMonitor.new.record(reason: reason, ip: request.remote_ip, user: requested_user) if requested_user
    confirm_neutrally
  end

  def suspicion
    return :honeypot if params.dig(:password_reset, :reference).present?

    rendered_at = antibot_verifier.verified(params[:antibot_stamp].to_s)
    return :invalid_stamp unless rendered_at.is_a?(Integer)

    :submitted_too_fast if Time.current - Time.zone.at(rendered_at) < MINIMUM_DWELL
  end

  def antibot_verifier
    Rails.application.message_verifier(:password_reset_antibot)
  end

  def requested_user
    return @requested_user if defined?(@requested_user)

    @requested_user = User.find_by_login(requested_login)
  end

  def requested_login
    params.dig(:password_reset, :login).to_s.strip
  end
end
