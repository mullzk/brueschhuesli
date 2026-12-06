# frozen_string_literal: true

class PasswordResetsController < ApplicationController
  allow_unauthenticated_access
  before_action :set_user_by_token, only: %i[edit update]

  def new
  end

  def edit
  end

  def create
    user = User.find_by_login(params.dig(:password_reset, :login))
    PasswordsMailer.reset(user).deliver_now if user

    flash[:notice] = "Falls ein Konto existiert, haben wir dir eine Mail mit einem Link zum Zurücksetzen geschickt."
    redirect_to new_session_path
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
end
