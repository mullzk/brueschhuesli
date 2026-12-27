# frozen_string_literal: true

module PasskeyNudging
  extend ActiveSupport::Concern

  private

  def after_password_change_path(user)
    return root_path unless browser_supports_passkeys? && user.passkey_nudge_allowed?

    nudge_towards_passkey(user)
  end

  def nudge_towards_passkey(user)
    user.record_passkey_nudge
    passkey_nudge_path
  end

  def browser_supports_passkeys?
    params[:passkeys_supported] == "1"
  end
end
