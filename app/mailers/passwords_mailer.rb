# frozen_string_literal: true

class PasswordsMailer < ApplicationMailer
  def reset(user)
    @user = user
    @reset_url = edit_password_reset_url(token: user.password_reset_token)
    @valid_for_minutes = user.password_reset_token_expires_in.in_minutes.to_i

    mail(to: user.email, subject: "Passwort zurücksetzen – Brüschhüsli")
  end
end
