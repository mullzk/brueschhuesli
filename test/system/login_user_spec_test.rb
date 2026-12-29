# frozen_string_literal: true

require "application_system_test_case"

class LoginUserSystemSpecTest < ApplicationSystemTestCase
  setup { stub_smtp_credentials }
  teardown { teardown_steps.each(&:call) }

  test "a user resets a forgotten password, lands logged in and may skip the passkey offer" do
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

    assert_text "Passwort gesetzt."
    assert_text "Passkey einrichten?"

    click_on "Überspringen, direkt zum Kalender"

    assert_selector ".calendar"
    assert_current_path root_path
  end

  test "a password change offers a passkey and leads to the calendar once one is added" do
    use_virtual_authenticator
    user = sign_in_as(password: "secret-password")
    visit edit_password_path
    change_password(from: "secret-password", to: "a fresh long passphrase")

    assert_text "Passwort geändert"
    assert_text "Passkey einrichten?"

    click_on "Passkey einrichten"

    assert_selector ".calendar"
    assert_current_path root_path
    assert_equal 1, user.passkeys.count
  end

  test "a password login offers a passkey, skipped until the next offer is due" do
    create(:user, name: "Anna Muster")
    log_in_with_password("Anna Muster", "correct horse battery")

    assert_text "Passkey einrichten?"

    click_on "Überspringen, direkt zum Kalender"
    click_on "Abmelden"
    log_in_with_password("Anna Muster", "correct horse battery")

    assert_selector ".calendar"
    assert_current_path root_path
  end

  test "a browser without the JSON helpers logs in by password straight to the calendar" do
    pretend_browser_lacks "PublicKeyCredential.parseCreationOptionsFromJSON"
    create(:user, name: "Anna Muster")
    log_in_with_password("Anna Muster", "correct horse battery")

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
    click_on "Admin"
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

  test "a passkey on the device logs in through the autofill" do
    use_virtual_authenticator
    user = sign_in_as
    add_passkey

    click_on "Abmelden"

    assert_selector ".calendar"
    assert_current_path root_path
    assert_predicate user.passkeys.sole.last_used_at, :present?
  end

  test "the passkey button logs in where the browser offers no autofill" do
    use_virtual_authenticator
    pretend_browser_lacks "PublicKeyCredential.isConditionalMediationAvailable"
    sign_in_as
    add_passkey
    click_on "Abmelden"

    click_on "Mit Passkey anmelden"

    assert_selector ".calendar"
    assert_current_path root_path
  end

  test "a passkey removed on the server is withdrawn from the device" do
    authenticator = use_virtual_authenticator
    sign_in_as
    add_passkey
    accept_confirm { click_on "Entfernen" }

    assert_text "Passkey entfernt."

    click_on "Abmelden"

    assert_text "Dieser Passkey ist nicht mehr gültig. Bitte mit Passwort anmelden."
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "the passkey is still on the device" if authenticator.credentials.any?
    end

    assert_no_selector ".calendar"
  end

  test "a supporting browser reveals the passkey entry points" do
    visit new_session_path

    assert_button "Mit Passkey anmelden"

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
    visit new_session_path

    assert_field "password"
    assert_no_button "Mit Passkey anmelden"
    assert_no_text "Passkey"

    sign_in_as

    visit account_path

    assert_link "Passwort ändern"
    assert_no_link "Passkeys verwalten"

    visit edit_password_path

    assert_field "Neues Passwort"
    assert_no_link href: passkeys_path
    assert_no_text "Passkey"

    change_password(from: "secret-password", to: "a fresh long passphrase")

    assert_selector ".calendar"
    assert_current_path root_path

    visit passkeys_path

    assert_no_button "Passkey hinzufügen"
    assert_no_text "unterstützt"
  end

  private

  # WebAuthn refuses an IP address as relying party id, so the browser has to
  # reach the test server as localhost instead of 127.0.0.1. Removing the
  # authenticator leaves Chrome's virtual environment on, which reports the
  # autofill as unavailable to every later test until it is disabled.
  def use_virtual_authenticator
    Capybara.app_host = "http://localhost"
    Capybara.always_include_port = true
    options = Selenium::WebDriver::VirtualAuthenticatorOptions.new(
      protocol: :ctap2, transport: :internal, resident_key: true, user_verification: true, user_verified: true
    )
    authenticator = page.driver.browser.add_virtual_authenticator(options)
    teardown_steps << lambda do
      authenticator.remove!
      page.driver.browser.execute_cdp("WebAuthn.disable")
      Capybara.app_host = nil
      Capybara.always_include_port = false
    end
    authenticator
  end

  def add_passkey
    visit passkeys_path
    click_on "Passkey hinzufügen"

    assert_text "noch nie"
  end

  def log_in_with_password(name, password)
    visit new_session_path
    fill_in "name", with: name
    fill_in "password", with: password
    click_button "Login"
  end

  def change_password(from:, to:)
    fill_in "Altes Passwort", with: from
    fill_in "Neues Passwort", with: to
    fill_in "Bestätigen", with: to
    click_on "Speichern"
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
