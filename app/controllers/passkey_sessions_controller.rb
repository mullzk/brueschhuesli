# frozen_string_literal: true

class PasskeySessionsController < ApplicationController
  include PasskeyRelyingParty

  allow_unauthenticated_access
  rate_limit to: 10, within: 3.minutes, only: :create, name: "address",
             store: Rails.configuration.x.security_store, with: -> { reject_throttled_attempt }

  def new
    options = relying_party.options_for_authentication(user_verification: "required")
    session[:passkey_authentication_challenge] = options.challenge
    render json: options
  end

  def create
    challenge = session.delete(:passkey_authentication_challenge)
    return reject_login if challenge.blank?

    passkey = Passkey.find_by(external_id: credential_params[:id])
    return reject_unknown_passkey if passkey.nil?

    credential = verify_credential(credential_params.to_h, challenge, passkey)
    return reject_login unless credential && may_log_in?(passkey.user, credential)

    passkey.record_use(sign_count: credential.sign_count)
    start_new_session_for(passkey.user)
    render json: { redirect: root_path }
  end

  private

  # The gem raises plain Ruby errors, not only WebAuthn::Error, on malformed input.
  def verify_credential(raw_credential, challenge, passkey)
    relying_party.verify_authentication(raw_credential, challenge, public_key: passkey.public_key,
                                                                   sign_count: passkey.sign_count,
                                                                   user_verification: true)
  rescue StandardError
    nil
  end

  def may_log_in?(user, credential)
    user.may_use_passkeys? && credential.user_handle == user.webauthn_id
  end

  def credential_params
    params.expect(credential: [ :type, :id, :rawId, :authenticatorAttachment,
                                { response: %i[authenticatorData clientDataJSON signature userHandle] } ])
  end

  def reject_login
    render json: { error: "Die Anmeldung mit Passkey ist fehlgeschlagen." }, status: :unprocessable_content
  end

  def reject_unknown_passkey
    render json: { error: "Dieser Passkey ist nicht mehr gültig. Bitte mit Passwort anmelden." }, status: :not_found
  end

  def reject_throttled_attempt
    render json: { error: "Zu viele Anmeldeversuche. Bitte warte einen Moment und versuche es dann erneut." },
           status: :too_many_requests
  end
end
