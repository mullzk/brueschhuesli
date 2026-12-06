# frozen_string_literal: true

# Spec-Tests — Vorhaben 5, System-Smokes (schmal, §11).
# Aktiviert schrittweise: Reset-Flow (§3, Schritt 5b), Invite-Annahme (§7,
# Schritt 22), Externe-Vermietung (§8, Schritt 23). Passkeys werden
# bewusst NICHT per System-Test geprüft (WebAuthn braucht einen virtuellen
# Authenticator) — die Verifikation erfolgt unit-seitig + manuell. Noch nicht
# aktivierte Tests bleiben auskommentiert.

require "application_system_test_case"

class LoginUserSystemSpecTest < ApplicationSystemTestCase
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

# class LoginUserSystemSpecTest < ApplicationSystemTestCase
#   test "an invited guest sets a password and is taken straight into the app" do
#     owner = create(:user, role: :owner)
#     external = ExternalInvitation.create(owner: owner, name: "Gast Smoke",
#                                          email: "guest-smoke@example.com", telefon: "")
#     visit edit_invitation_path(token: external.generate_token_for(:invite))
#
#     fill_in "Passwort", with: "the guests own passphrase"
#     fill_in "Passwort bestätigen", with: "the guests own passphrase"
#     click_on "Passwort setzen"
#
#     assert_current_path root_path
#   end
#
#   test "an owner books external use and creates the guest from the form" do
#     login_as_owner_through_ui
#     visit new_reservation_path
#     select "Nutzung durch Dritte", from: "Typ"
#
#     select "➕ Neuer Gast…", from: "Gast"
#     fill_in "Name", with: "Familie Smoke"
#     fill_in "E-Mail", with: "familie-smoke@example.com"
#     fill_in "Von", with: "2026-09-01T14:00"
#     fill_in "Bis", with: "2026-09-03T11:00"
#     click_on "Speichern"
#
#     assert_text "Familie Smoke"
#   end
# end
