# frozen_string_literal: true

require "application_system_test_case"

class PasskeyNudgeTest < ApplicationSystemTestCase
  test "a password change that succeeds only on the second attempt still offers a passkey" do
    sign_in_as(password: "secret-password")
    visit edit_password_path
    change_password(from: "a wrong passphrase")

    assert_text "Altes Passwort ist ungültig"

    change_password(from: "secret-password")

    assert_text "Passkey einrichten?"
  end

  test "cancelling the browser dialog stays on the offer and allows another attempt" do
    sign_in_as
    visit passkey_nudge_path

    assert_button "Passkey einrichten"
    page.execute_script("navigator.credentials.create = () => Promise.reject(new DOMException('cancelled', 'NotAllowedError'))")
    click_on "Passkey einrichten"

    assert_button "Passkey einrichten", disabled: false
    assert_current_path passkey_nudge_path
    assert_link "Überspringen, direkt zum Kalender"
  end

  test "the offer fits the mobile viewport" do
    resize_to(:mobile)
    sign_in_as
    visit passkey_nudge_path

    assert_button "Passkey einrichten"
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
  end

  private

  def change_password(from:)
    fill_in "Altes Passwort", with: from
    fill_in "Neues Passwort", with: "a fresh long passphrase"
    fill_in "Bestätigen", with: "a fresh long passphrase"
    click_on "Speichern"
  end
end
