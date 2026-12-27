# frozen_string_literal: true

require "application_system_test_case"

class LoginUserSystemSpecTest < ApplicationSystemTestCase
  setup { stub_smtp_credentials }
  teardown { teardown_steps.each(&:call) }

  test "a user resets a forgotten password and lands logged in" do
    user = create(:user, email: "smoke@example.com")
    visit new_session_path
    click_on "Passwort vergessen?"

    assert_no_text "aus technischen Gründen nicht möglich"
    travel 1.minute
    fill_in "Name oder E-Mail", with: user.email
    click_on "Link senden"

    assert_text "Falls ein Konto existiert"

    visit edit_password_reset_path(token: user.password_reset_token)
    fill_in "Neues Passwort", with: "a fresh long passphrase"
    fill_in "Passwort bestätigen", with: "a fresh long passphrase"
    click_on "Passwort setzen"

    assert_selector ".calendar"
    assert_current_path root_path
  end

  test "the house QR link logs in and lands on the calendar" do
    create(:user, name: "haus", role: :shared_account, password: "a-long-random-house-token")

    visit "#{local_login_path('haus')}#a-long-random-house-token"

    assert_selector ".calendar"
    assert_current_path root_path
  end

  test "the house link without a token stays on the page and points to the login" do
    create(:user, name: "haus", role: :shared_account, password: "a-long-random-house-token")

    visit local_login_path("haus")

    assert_link href: new_session_path
    assert_no_field type: "password"
    assert_no_selector ".calendar"
    assert_current_path local_login_path("haus")
  end

  test "a user adds a passkey from their account page" do
    authenticator = use_virtual_authenticator
    user = sign_in_as
    click_on "Meine Daten"
    click_on "Passkeys verwalten"
    click_on "Passkey hinzufügen"

    assert_text "noch nie"

    device_credential = authenticator.credentials.sole
    passkey = user.passkeys.sole

    assert_equal base64url(device_credential.id), passkey.external_id
    assert_equal user.reload.webauthn_id, base64url(device_credential.user_handle)
    assert_equal "localhost", device_credential.rp_id
  end

  test "the same device cannot add a second passkey" do
    use_virtual_authenticator
    user = sign_in_as
    visit passkeys_path
    click_on "Passkey hinzufügen"

    assert_text "noch nie"

    click_on "Passkey hinzufügen"

    assert_text "Auf diesem Gerät ist bereits ein Passkey gespeichert."
    assert_equal 1, user.passkeys.count
  end

  test "a supporting browser reveals the passkey entry points" do
    sign_in_as

    visit account_path

    assert_link "Passkeys verwalten"

    visit edit_password_path

    assert_link href: passkeys_path

    visit passkeys_path

    assert_button "Passkey hinzufügen"
  end

  test "a browser without the JSON helpers shows nothing about passkeys" do
    pretend_browser_lacks "PublicKeyCredential.parseRequestOptionsFromJSON"
    sign_in_as

    visit account_path

    assert_link "Passwort ändern"
    assert_no_link "Passkeys verwalten"

    visit edit_password_path

    assert_field "Neues Passwort"
    assert_no_link href: passkeys_path
    assert_no_text "Passkey"

    visit passkeys_path

    assert_no_button "Passkey hinzufügen"
    assert_no_text "unterstützt"
  end

  private

  # WebAuthn refuses an IP address as relying party id, so the browser has to
  # reach the test server as localhost instead of 127.0.0.1.
  def use_virtual_authenticator
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    options = Selenium::WebDriver::VirtualAuthenticatorOptions.new(
      protocol: :ctap2, transport: :internal, resident_key: true, user_verification: true, user_verified: true
    )
    authenticator = page.driver.browser.add_virtual_authenticator(options)
    teardown_steps << lambda do
      authenticator.remove!
      Capybara.app_host = nil
      Capybara.always_include_port = false
    end
    authenticator
  end

  def pretend_browser_lacks(function)
    script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: "delete #{function}")
    teardown_steps << -> { page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"]) }
  end

  def teardown_steps
    @teardown_steps ||= []
  end

  def base64url(bytes)
    Base64.urlsafe_encode64(bytes.pack("C*"), padding: false)
  end
end
