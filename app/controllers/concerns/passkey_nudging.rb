# frozen_string_literal: true

module PasskeyNudging
  extend ActiveSupport::Concern

  private

  def after_password_change_path(user)
    passkey_nudge_due?(user) ? passkey_nudge_path : root_path
  end

  def passkey_nudge_due?(user)
    params[:passkeys_supported] == "1" && user.may_use_passkeys? && user.passkeys.none?
  end
end
