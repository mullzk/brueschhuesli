# frozen_string_literal: true

require "application_system_test_case"

class LoginUserSystemSpecTest < ApplicationSystemTestCase
  setup { stub_smtp_credentials }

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
end
