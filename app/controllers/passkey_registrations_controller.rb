# frozen_string_literal: true

class PasskeyRegistrationsController < ApplicationController
  DEVICE_NAMES_BY_USER_AGENT = {
    "iPhone" => "iPhone",
    "iPad" => "iPad",
    "Macintosh" => "Mac",
    "Android" => "Android",
    "Windows" => "Windows"
  }.freeze

  before_action :require_passkey_user

  def new
    options = registration_options
    session[:passkey_registration_challenge] = options.challenge
    render json: options
  end

  def create
    challenge = session.delete(:passkey_registration_challenge)
    return reject_registration if challenge.blank?

    passkey = build_passkey(verify_credential(challenge))
    return reject_registration unless passkey.save

    render json: { id: passkey.id, nickname: passkey.nickname }, status: :created
  rescue WebAuthn::Error
    reject_registration
  end

  private

  def require_passkey_user
    deny_access unless current_user.may_use_passkeys?
  end

  def relying_party
    WebAuthn::RelyingParty.new(id: request.host, allowed_origins: [ request.base_url ], name: "Brüschhüsli")
  end

  def registration_options
    relying_party.options_for_registration(
      user: { id: current_user.ensure_webauthn_id, name: current_user.name, display_name: current_user.name },
      exclude: current_user.passkeys.pluck(:external_id),
      authenticator_selection: { resident_key: "required", user_verification: "required" },
      attestation: "none"
    )
  end

  def verify_credential(challenge)
    relying_party.verify_registration(credential_params.to_h, challenge, user_verification: true)
  end

  def build_passkey(credential)
    current_user.passkeys.new(
      external_id: credential.id,
      public_key: credential.public_key,
      sign_count: credential.sign_count,
      nickname: params[:nickname].presence || device_name
    )
  end

  def credential_params
    params.expect(credential: [ :type, :id, :rawId, :authenticatorAttachment,
                                { response: %i[attestationObject clientDataJSON] } ])
  end

  def device_name
    user_agent = request.user_agent.to_s
    DEVICE_NAMES_BY_USER_AGENT.find { |marker, _| user_agent.include?(marker) }&.last || "Passkey"
  end

  def reject_registration
    render json: { error: "Der Passkey konnte nicht registriert werden." }, status: :unprocessable_content
  end
end
