# frozen_string_literal: true

class PasskeysController < ApplicationController
  before_action :require_passkey_user
  before_action :set_passkey, only: %i[update destroy]

  def index
    @passkeys = own_passkeys
  end

  def update
    if @passkey.update(passkey_params)
      flash[:notice] = "Passkey umbenannt."
      redirect_to passkeys_path
    else
      @passkeys = own_passkeys
      render :index, status: :unprocessable_content
    end
  end

  def destroy
    @passkey.destroy!
    flash[:notice] = "Passkey entfernt."
    redirect_to passkeys_path
  end

  private

  def set_passkey
    @passkey = current_user.passkeys.find(params.expect(:id))
  end

  def own_passkeys
    current_user.passkeys.order(:created_at, :id)
  end

  def passkey_params
    params.expect(passkey: [ :nickname ])
  end
end
