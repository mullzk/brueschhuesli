# frozen_string_literal: true

class PasswordResetsController < ApplicationController
  MINIMUM_DWELL = 2.seconds

  allow_unauthenticated_access
  before_action :set_user_by_token, only: %i[edit update]
  before_action :drop_request, only: :create, if: :suspicious_request?
  rate_limit to: 3, within: 15.minutes, only: :create, name: "address",
             store: Rails.configuration.x.security_store, with: -> { drop_request }
  rate_limit to: 3, within: 15.minutes, only: :create, name: "account", by: -> { requested_account_key },
             store: Rails.configuration.x.security_store, with: -> { drop_request }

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
      start_new_session_for(@user)
      flash[:notice] = "Passwort gesetzt."
      redirect_to root_path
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

  def drop_request
    confirm_neutrally
  end

  def suspicious_request?
    honeypot_filled? || !dwelled_long_enough?
  end

  def honeypot_filled?
    params.dig(:password_reset, :reference).present?
  end

  def dwelled_long_enough?
    rendered_at = antibot_verifier.verified(params[:antibot_stamp].to_s)
    rendered_at.is_a?(Integer) && Time.current - Time.zone.at(rendered_at) >= MINIMUM_DWELL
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

  def requested_account_key
    requested_user ? "user:#{requested_user.id}" : "login:#{requested_login.downcase}"
  end
end
