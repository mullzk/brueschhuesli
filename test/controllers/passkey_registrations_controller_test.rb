# frozen_string_literal: true

require "test_helper"
require "webauthn/fake_client"

class PasskeyRegistrationsControllerTest < ActionDispatch::IntegrationTest
  ORIGIN = "http://www.example.com"

  test "a genuine browser credential is registered and its stored key verifies a later login" do
    user = login_as_user
    browser = browser_at(ORIGIN)

    register(browser.create(challenge: request_challenge, user_verified: true))

    assert_response :created
    assert login_verifies?(browser, user.passkeys.sole)
  end

  test "a credential created without user verification is rejected" do
    login_as_user

    register(browser_at(ORIGIN).create(challenge: request_challenge, user_verified: false))

    assert_rejected
  end

  test "a credential created on another site is rejected" do
    login_as_user
    foreign_browser = browser_at("http://evil.example")

    register(foreign_browser.create(challenge: request_challenge, rp_id: "www.example.com", user_verified: true))

    assert_rejected
  end

  test "a credential answering another challenge is rejected" do
    login_as_user
    outdated_challenge = request_challenge
    request_challenge

    register(browser_at(ORIGIN).create(challenge: outdated_challenge, user_verified: true))

    assert_rejected
  end

  test "an overlong nickname is rejected" do
    login_as_user

    register(browser_at(ORIGIN).create(challenge: request_challenge, user_verified: true), nickname: "a" * 256)

    assert_rejected
  end

  test "a request without a credential is a bad request" do
    login_as_user
    request_challenge

    post passkey_registration_path, params: { nickname: "iPhone" }, as: :json

    assert_response :bad_request
  end

  private

  def browser_at(origin)
    WebAuthn::FakeClient.new(origin, encoding: :base64url)
  end

  def request_challenge
    get new_passkey_registration_path, as: :json
    response.parsed_body["challenge"]
  end

  def register(credential, nickname: "iPhone")
    post passkey_registration_path, params: { credential: credential, nickname: nickname }, as: :json
  end

  def login_verifies?(browser, passkey)
    relying_party = WebAuthn::RelyingParty.new(id: "www.example.com", allowed_origins: [ ORIGIN ])
    challenge = relying_party.options_for_authentication.challenge
    assertion = browser.get(challenge: challenge, user_verified: true, sign_count: passkey.sign_count + 1)

    relying_party.verify_authentication(assertion, challenge, public_key: passkey.public_key,
                                                              sign_count: passkey.sign_count, user_verification: true)
  end

  def assert_rejected
    assert_response :unprocessable_content
    assert_equal 0, Passkey.count
  end
end
