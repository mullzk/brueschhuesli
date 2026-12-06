# frozen_string_literal: true

class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[new create]

  def new
  end

  def create
    user = User.authenticate(params[:name], params[:password])
    if user
      start_new_session_for(user)
      redirect_to root_path
    else
      flash.now[:notice] = "Ungültige Benutzer/Passwort Kombination"
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    terminate_session
    flash[:notice] = "Logged out"
    redirect_to new_session_path
  end
end
