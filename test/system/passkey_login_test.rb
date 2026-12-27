# frozen_string_literal: true

require "application_system_test_case"

class PasskeyLoginTest < ApplicationSystemTestCase
  CANCELLED = "Promise.reject(new DOMException('cancelled', 'NotAllowedError'))"
  UNANSWERED = "new Promise(() => {})"
  UNKNOWN_PASSKEY = "Promise.resolve({ id: 'eHh4', toJSON: () => ({ type: 'public-key', id: 'eHh4', rawId: 'eHh4', response: { signature: 'eHh4' } }) })"

  teardown { remove_browser_stub }

  test "leaving the login page through a Turbo visit aborts the autofill" do
    answer_passkey_requests_with UNANSWERED
    visit new_session_path
    wait_for_passkey_requests 1

    click_on "Passwort vergessen?"

    assert_current_path new_password_reset_path
    assert_equal [ true ], passkey_requests.pluck("aborted")
  end

  test "the button replaces the pending autofill with a request of its own" do
    answer_passkey_requests_with UNANSWERED
    visit new_session_path
    wait_for_passkey_requests 1

    click_on "Mit Passkey anmelden"
    wait_for_passkey_requests 2

    assert_equal [ true, false ], passkey_requests.pluck("aborted")
    assert_equal [ "conditional", nil ], passkey_requests.pluck("mediation")
  end

  test "cancelling the button dialog stays silent and offers the autofill again" do
    answer_passkey_requests_with "options.mediation ? #{UNANSWERED} : #{CANCELLED}"
    visit new_session_path
    wait_for_passkey_requests 1

    click_on "Mit Passkey anmelden"
    wait_for_passkey_requests 3

    assert_equal "conditional", passkey_requests.last["mediation"]
    assert_button "Mit Passkey anmelden", disabled: false
    assert_selector "[role=status]", exact_text: "", visible: :all
  end

  test "a user cancelling the autofill is offered it again" do
    cancelled_after_a_while = "new Promise((_, reject) => setTimeout(() => reject(new DOMException('cancelled', 'NotAllowedError')), 700))"
    answer_passkey_requests_with "passkeyRequests.length === 1 ? #{cancelled_after_a_while} : #{UNANSWERED}"
    visit new_session_path

    wait_for_passkey_requests 2

    assert_equal %w[conditional conditional], passkey_requests.pluck("mediation")
  end

  test "a browser refusing the autofill outright is not asked over and over" do
    answer_passkey_requests_with CANCELLED
    visit new_session_path
    wait_for_passkey_requests 1

    page.evaluate_async_script("setTimeout(arguments[0], 400)")

    assert_equal 1, passkey_requests.size
    assert_selector "[role=status]", exact_text: "", visible: :all
  end

  test "the button shows the message of the server and can be used again" do
    answer_passkey_requests_with "options.mediation ? #{UNANSWERED} : #{UNKNOWN_PASSKEY}"
    visit new_session_path

    click_on "Mit Passkey anmelden"

    assert_text "Dieser Passkey ist nicht mehr gültig. Bitte mit Passwort anmelden."
    assert_button "Mit Passkey anmelden", disabled: false
  end

  test "the login page fits the mobile viewport" do
    resize_to(:mobile)
    visit new_session_path

    assert_button "Mit Passkey anmelden"
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
  end

  private

  def answer_passkey_requests_with(promise)
    source = <<~JS
      window.passkeyRequests = []
      navigator.credentials.get = options => {
        const request = { mediation: options.mediation ?? null, aborted: false }
        options.signal.addEventListener("abort", () => { request.aborted = true })
        passkeyRequests.push(request)
        return #{promise}
      }
    JS
    @browser_stub = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: source)
  end

  def remove_browser_stub
    return unless @browser_stub

    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: @browser_stub["identifier"])
  end

  def passkey_requests
    page.evaluate_script("window.passkeyRequests")
  end

  def wait_for_passkey_requests(count)
    page.document.synchronize do
      raise Capybara::ExpectationNotMet, "expected #{count} passkey requests" if passkey_requests.size < count
    end
  end
end
