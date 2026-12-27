# frozen_string_literal: true

class PasswordsController < ApplicationController
  include PasskeyNudging

  before_action :require_password_changer

  def edit
    @user = Current.user
  end

  def update
    @user = Current.user
    unless User.authenticate(@user.name, params[:old_password])
      flash.now[:notice] = "Altes Passwort ist ungültig"
      return render :edit, status: :unprocessable_content
    end

    if @user.update(password_params)
      reset_other_sessions
      flash[:notice] = "Passwort geändert"
      redirect_to after_password_change_path(@user)
    else
      flash.now[:notice] = "Passwort konnte nicht geändert werden"
      render :edit, status: :unprocessable_content
    end
  end

  private

  def require_password_changer
    deny_access unless current_user.may_change_password?
  end

  def password_params
    params.fetch(:user, {}).permit(:password, :password_confirmation)
  end

  def reset_other_sessions
    @user.sessions.where.not(id: Current.session.id).destroy_all
  end
end
