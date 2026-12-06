# frozen_string_literal: true

class PasswordResetsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]

  def new
  end

  def create
    user = User.find_by_login(params.dig(:password_reset, :login))
    PasswordsMailer.reset(user).deliver_now if user

    flash[:notice] = "Falls ein Konto existiert, haben wir dir eine Mail mit einem Link zum Zurücksetzen geschickt."
    redirect_to new_session_path
  end
end
