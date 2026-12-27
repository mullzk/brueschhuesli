# frozen_string_literal: true

require "application_system_test_case"

class PasskeysTest < ApplicationSystemTestCase
  test "cancelling the browser dialog shows no message and allows another attempt" do
    open_passkeys_page
    answer_browser_dialog_with "Promise.reject(new DOMException('cancelled', 'NotAllowedError'))"

    click_on "Passkey hinzufügen"

    assert_button "Passkey hinzufügen", disabled: false
    assert_selector "[role=status]", exact_text: "", visible: :all
  end

  test "a registration the server rejects shows the message of the server" do
    open_passkeys_page
    answer_browser_dialog_with "Promise.resolve({ toJSON: () => ({ type: 'public-key', id: 'eHh4', rawId: 'eHh4', response: { attestationObject: 'oA', clientDataJSON: 'e30' } }) })"

    click_on "Passkey hinzufügen"

    assert_text "Der Passkey konnte nicht registriert werden."
    assert_button "Passkey hinzufügen", disabled: false
  end

  test "renaming and removing a passkey" do
    user = open_passkeys_page { |owner| create(:passkey, user: owner, nickname: "Mac") }

    fill_in "passkey[nickname]", with: "Laptop"
    click_on "Umbenennen"

    assert_text "Passkey umbenannt."

    accept_confirm { click_on "Entfernen" }

    assert_text "Passkey entfernt."
    assert_empty user.passkeys.reload
  end

  test "the passkey list and the account page fit the mobile viewport" do
    resize_to(:mobile)
    open_passkeys_page { |owner| create(:passkey, user: owner, nickname: "Mac") }

    assert_fits_viewport

    visit account_path

    assert_link "Passkeys verwalten"
    assert_fits_viewport
  end

  private

  def open_passkeys_page
    user = sign_in_as
    yield user if block_given?
    visit passkeys_path

    assert_button "Passkey hinzufügen"
    user
  end

  def assert_fits_viewport
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "#{current_path} overflows horizontally"
  end

  def answer_browser_dialog_with(promise)
    page.execute_script("navigator.credentials.create = () => #{promise}")
  end
end
