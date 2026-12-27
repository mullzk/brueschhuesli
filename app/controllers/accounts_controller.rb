# frozen_string_literal: true

class AccountsController < ApplicationController
  before_action :require_account_holder

  def show
    @user = current_user
  end

  def update
    @user = current_user
    if @user.update(account_params)
      flash[:notice] = "Angaben gespeichert."
      redirect_to account_path
    else
      render :show, status: :unprocessable_content
    end
  end

  private

  def require_account_holder
    deny_access unless current_user.may_edit_own_account?
  end

  def account_params
    params.expect(user: %i[name email telefon])
  end
end
