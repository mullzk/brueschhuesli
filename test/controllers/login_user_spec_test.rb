# frozen_string_literal: true

# Spec-Tests — Vorhaben 5, Controller-/Integrations-Schicht.
# Aktiviert schrittweise: Passwort-Mindestlänge (§4, Schritt 2), Reset (§3,
# Schritt 5), Reset-Härtung (§5, Schritte 6–7), Login-Backoff (§4 d, Schritt
# 8), Schwaches-Passwort-Hinweis (§4 e, Schritt 9), Nudge-Vorrang-Leiter (§4, Schritt 16), Passkeys (§6, Schritte 12/14),
# Invite-Annahme (§7, Schritt 22), Externe-Vermietung (§8, Schritt 23). Noch
# nicht aktivierte Tests bleiben auskommentiert. Die WebAuthn-Zeremonien
# werden über gestubbte RelyingParty-Nahtstellen geprüft (kein echter
# Authenticator).

require "test_helper"

class LoginUserControllerSpecTest < ActionDispatch::IntegrationTest
  # --- Schritt 2: Passwort-Mindestlänge (§4) --------------------------------

  test "changing to a password shorter than 12 characters is rejected" do
    user = login_as_user(password: "the old passphrase")
    patch password_path, params: {
      old_password: "the old passphrase",
      user: { password: "too short", password_confirmation: "too short" }
    }

    assert_response :unprocessable_content
    assert_select "#error_explanation", /ist zu kurz \(weniger als 12 Zeichen\)/
    assert User.authenticate(user.name, "the old passphrase")
  end

  test "every form that sets a password recommends a passphrase" do
    owner = login_as_user(role: :owner)

    [ edit_password_path, new_user_path, edit_user_path(owner) ].each do |path|
      get path

      assert_select "form", /mindestens 12 Zeichen/i
      assert_select "form", /Leerzeichen/
    end
  end

  # --- Schritt 5: Passwort-Reset anfordern (§3) -----------------------------

  test "the login form links to the password reset" do
    get new_session_path

    assert_select "a[href=?]", new_password_reset_path, text: "Passwort vergessen?"
  end

  test "the reset form asks for name or email without being logged in" do
    get new_password_reset_path

    assert_response :success
    assert_select "form[action=?] input[name=?]", password_reset_path, "password_reset[login]"
    assert_select "label", "Name oder E-Mail"
  end

  test "requesting a reset by email sends exactly one mail to that user" do
    user = create(:user, email: "reset@example.com")

    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      request_reset(login: "reset@example.com")
    end
    assert_equal [ user.email ], ActionMailer::Base.deliveries.last.to
  end

  test "requesting a reset by name sends the mail as well" do
    user = create(:user, name: "Anna Muster")

    request_reset(login: "Anna Muster")

    assert_equal [ user.email ], ActionMailer::Base.deliveries.last.to
  end

  test "requesting a reset for an unknown login sends no mail" do
    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      request_reset(login: "nobody@example.com")
    end
  end

  test "requesting a reset never reveals whether the account exists" do
    request_reset(login: "nobody@example.com")
    unknown = [ response.location, flash[:notice] ]

    create(:user, email: "real@example.com")
    request_reset(login: "real@example.com")

    assert_redirected_to new_session_path
    assert_equal unknown, [ response.location, flash[:notice] ]
    assert_match(/Falls ein Konto existiert/, flash[:notice])
  end

  test "the reset mail links back to the host and protocol of the request" do
    https!
    create(:user, email: "link@example.com")
    request_reset(login: "link@example.com")

    link = ActionMailer::Base.deliveries.last.text_part.body.decoded[%r{https?://\S+}]

    assert_match %r{\Ahttps://www\.example\.com/password_reset/edit\?token=}, link
  end

  test "the login of a reset request is filtered from the log" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("password_reset" => { "login" => "anna@example.com" })

    assert_no_match(/anna/, filtered.to_s)
  end

  # --- Schritt 5b: Passwort-Reset abschliessen (§3) -------------------------

  test "the reset link opens a form for the new password" do
    user = create(:user, name: "Anna Muster")
    token = user.password_reset_token

    get edit_password_reset_path(token: token)

    assert_response :success
    assert_select "form[action=?]", password_reset_path do
      assert_select "input[type=hidden][name=token][value=?]", token
      assert_select "input[autocomplete=username][value=?]", "Anna Muster"
      assert_select "input[type=password][name=?]", "password_reset[password]"
      assert_select "input[type=password][name=?]", "password_reset[password_confirmation]"
      assert_select "label", "Neues Passwort"
      assert_select "label", "Passwort bestätigen"
      assert_select "input[type=submit][value=?]", "Passwort setzen"
    end
    assert_select "form", /mindestens 12 Zeichen/i
    assert_select "legend", /Anna Muster/
  end

  test "completing a reset sets the new password and logs the user in" do
    user = create(:user, password: "the forgotten passphrase")

    complete_reset(token: user.password_reset_token, password: "a fresh long passphrase")

    assert_redirected_to root_path
    assert_equal "Passwort gesetzt.", flash[:notice]
    assert User.authenticate(user.name, "a fresh long passphrase")
    assert_not User.authenticate(user.name, "the forgotten passphrase")
    get root_path

    assert_response :success
  end

  test "completing a reset leaves the sessions on other devices intact" do
    user = create(:user)
    other = user.sessions.create!(user_agent: "other", ip_address: "10.0.0.1")

    complete_reset(token: user.password_reset_token, password: "a fresh long passphrase")

    assert_redirected_to root_path
    assert Session.exists?(other.id)
  end

  test "completing a reset ends the session someone else had open in this browser" do
    previous = login_as_user(name: "Previous User", email: "previous@example.com")
    previous_session = previous.sessions.sole
    user = create(:user, name: "Resetting User")

    complete_reset(token: user.password_reset_token, password: "a fresh long passphrase")

    assert_not Session.exists?(previous_session.id)
    get edit_password_path

    assert_select "legend", /Resetting User/
  end

  test "a reset link works only once" do
    user = create(:user)
    token = user.password_reset_token
    complete_reset(token: token, password: "a fresh long passphrase")
    delete session_path

    complete_reset(token: token, password: "an attackers passphrase")

    assert_redirected_to new_password_reset_path
    assert User.authenticate(user.name, "a fresh long passphrase")
  end

  test "an invalid reset link leads back to requesting a new one" do
    get edit_password_reset_path(token: "forged")

    assert_redirected_to new_password_reset_path
    assert_equal "Der Link ist ungültig oder abgelaufen. Fordere bitte einen neuen an.", flash[:notice]
  end

  test "an expired reset link leads back to requesting a new one" do
    user = create(:user)
    token = user.password_reset_token

    travel 16.minutes do
      get edit_password_reset_path(token: token)

      assert_redirected_to new_password_reset_path
    end
  end

  test "submitting with an invalid token logs nobody in" do
    create(:user)

    complete_reset(token: "forged", password: "a fresh long passphrase")

    assert_redirected_to new_password_reset_path
    get root_path

    assert_redirected_to new_session_path
  end

  test "submitting with an invalid token keeps the old password" do
    user = create(:user, password: "the forgotten passphrase")

    complete_reset(token: "forged", password: "a fresh long passphrase")

    assert User.authenticate(user.name, "the forgotten passphrase")
    assert_not User.authenticate(user.name, "a fresh long passphrase")
  end

  test "submitting with an expired token changes nothing" do
    user = create(:user, password: "the forgotten passphrase")
    token = user.password_reset_token

    travel 16.minutes do
      complete_reset(token: token, password: "a fresh long passphrase")
    end

    assert_redirected_to new_password_reset_path
    assert User.authenticate(user.name, "the forgotten passphrase")
  end

  test "a blank password is rejected and does not log the user in" do
    user = create(:user, password: "the forgotten passphrase")
    token = user.password_reset_token

    complete_reset(token: token, password: "")

    assert_response :unprocessable_content
    assert_select "#error_explanation", /Passwort muss ausgefüllt werden/
    assert_select "input[type=hidden][name=token][value=?]", token
    assert User.authenticate(user.name, "the forgotten passphrase")
    get root_path

    assert_redirected_to new_session_path
  end

  test "a too short password is rejected and the form keeps the token" do
    user = create(:user)
    token = user.password_reset_token

    complete_reset(token: token, password: "too short")

    assert_response :unprocessable_content
    assert_select "#error_explanation", /ist zu kurz \(weniger als 12 Zeichen\)/
    assert_select "input[type=hidden][name=token][value=?]", token
    get root_path

    assert_redirected_to new_session_path
  end

  test "a mismatching confirmation is rejected and the form keeps the token" do
    user = create(:user)
    token = user.password_reset_token

    complete_reset(token: token, password: "a fresh long passphrase",
                   confirmation: "a different passphrase")

    assert_response :unprocessable_content
    assert_select "#error_explanation", /Passwort-Bestätigung/
    assert_select "input[type=hidden][name=token][value=?]", token
    get root_path

    assert_redirected_to new_session_path
  end

  test "a legacy user moves to bcrypt by resetting the password" do
    user = create(:user)
    user.update_columns(password_digest: nil, salt: "legacy-salt",
                        hashed_password: User.legacy_hash("old secret", "legacy-salt"))

    complete_reset(token: user.password_reset_token, password: "a fresh long passphrase")

    user.reload

    assert_predicate user.password_digest, :present?
    assert_nil user.salt
    assert_nil user.hashed_password
    assert User.authenticate(user.name, "a fresh long passphrase")
  end

  test "the reset token is filtered from the log" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    assert_no_match(/secret-token/, filter.filter("token" => "secret-token").to_s)
  end

  # --- Schritt 6: Reset-Formular-Härtung (§5) -------------------------------

  test "the reset form carries a honeypot hidden from people" do
    get new_password_reset_path

    assert_select "[aria-hidden=true] input[name=?]", "password_reset[reference]" do |honeypot|
      assert_equal "-1", honeypot.sole["tabindex"]
      assert_equal "off", honeypot.sole["autocomplete"]
    end
  end

  test "the reset form can only be submitted once javascript has run" do
    get new_password_reset_path

    assert_select "form[data-controller=antibot][data-antibot-stamp-value]" do
      assert_select "input[type=hidden][name=antibot_stamp]" do |stamp_field|
        assert_empty stamp_field.sole["value"].to_s
      end
      assert_select "input[type=submit][disabled]"
    end
    assert_select "*", text: "Der Passwort-Reset ist hier aus technischen Gründen nicht möglich. " \
                             "Versuche es von einem anderen PC/Tablet/Telefon aus oder melde Dich bei Stefan."
  end

  test "a filled honeypot silently drops the request" do
    create(:user, email: "victim@example.com")

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      request_reset(login: "victim@example.com", honeypot: "i am a bot")
    end
    assert_neutral_confirmation
  end

  test "submitting faster than two seconds after rendering silently drops the request" do
    create(:user, email: "victim@example.com")

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      request_reset(login: "victim@example.com", dwell: 1.second)
    end
    assert_neutral_confirmation
  end

  test "submitting two seconds after rendering sends the mail" do
    create(:user, email: "patient@example.com")

    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      request_reset(login: "patient@example.com", dwell: 2.seconds)
    end
  end

  test "a form left open for a long time still sends the mail" do
    create(:user, email: "slow@example.com")

    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      request_reset(login: "slow@example.com", dwell: 1.week)
    end
  end

  test "a request without the render stamp silently drops" do
    create(:user, email: "victim@example.com")

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      post password_reset_path, params: { password_reset: { login: "victim@example.com", reference: "" } }
    end
    assert_neutral_confirmation
  end

  test "a request with a forged render stamp silently drops" do
    create(:user, email: "victim@example.com")

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      post password_reset_path, params: {
        antibot_stamp: "forged", password_reset: { login: "victim@example.com", reference: "" }
      }
    end
    assert_neutral_confirmation
  end

  test "a fourth request for the same account within 15 minutes is dropped" do
    create(:user, email: "target@example.com")
    3.times { |i| request_reset(login: "target@example.com", ip: "10.0.0.#{i}") }

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      request_reset(login: "target@example.com", ip: "10.0.0.99")
    end
    assert_neutral_confirmation
  end

  test "requests by name and by email count against the same account" do
    create(:user, name: "Anna Muster", email: "anna@example.com")
    request_reset(login: "Anna Muster", ip: "10.0.0.1")
    request_reset(login: "anna@example.com", ip: "10.0.0.2")
    request_reset(login: "Anna Muster", ip: "10.0.0.3")

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      request_reset(login: "anna@example.com", ip: "10.0.0.4")
    end
  end

  test "a fourth request from the same address within 15 minutes is dropped" do
    %w[a b c d].each { |key| create(:user, email: "#{key}@example.com") }
    %w[a b c].each { |key| request_reset(login: "#{key}@example.com", ip: "10.0.0.1") }

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      request_reset(login: "d@example.com", ip: "10.0.0.1")
    end
    assert_neutral_confirmation
  end

  test "the rate limit lifts after 15 minutes" do
    create(:user, email: "target@example.com")
    3.times { request_reset(login: "target@example.com") }

    travel 15.minutes

    assert_difference -> { ActionMailer::Base.deliveries.size }, 1 do
      request_reset(login: "target@example.com")
    end
  end

  # --- Schritt 7: Missbrauchs-Zähler + Admin-Alarm (§5) ---------------------

  test "the fifth dropped request against an account alerts the admin" do
    stub_smtp_credentials
    create(:user, email: "target@example.com")
    4.times { request_reset(login: "target@example.com", honeypot: "bot") }

    assert_empty admin_alerts

    request_reset(login: "target@example.com", honeypot: "bot")

    assert_equal 1, admin_alerts.size
  end

  test "dropped requests for unknown logins never alert the admin" do
    stub_smtp_credentials
    6.times { request_reset(login: "nobody@example.com", honeypot: "bot") }

    assert_empty admin_alerts
  end

  test "rate limit hits against an account count as abuse" do
    stub_smtp_credentials
    create(:user, email: "target@example.com")
    8.times { |i| request_reset(login: "target@example.com", ip: "10.0.0.#{i}") }

    assert_equal 1, admin_alerts.size
    assert_includes admin_alerts.sole.text_part.body.decoded, "Rate-Limit pro Konto überschritten"
  end

  test "further abuse within the hour raises no second alert" do
    stub_smtp_credentials
    create(:user, email: "target@example.com")
    10.times { request_reset(login: "target@example.com", honeypot: "bot") }

    assert_equal 1, admin_alerts.size
  end

  test "abuse after the cooldown hour alerts the admin again" do
    stub_smtp_credentials
    create(:user, email: "target@example.com")
    5.times { request_reset(login: "target@example.com", honeypot: "bot") }

    travel 1.hour
    5.times { request_reset(login: "target@example.com", honeypot: "bot") }

    assert_equal 2, admin_alerts.size
  end

  test "the alert explains the incidents and what to do next" do
    stub_smtp_credentials
    create(:user, name: "Anna Muster", email: "anna@example.com")
    5.times { request_reset(login: "anna@example.com", honeypot: "bot", ip: "203.0.113.7") }

    alert = admin_alerts.sole
    body = alert.text_part.body.decoded

    assert_equal "Verdächtige Passwort-Reset-Anfragen – Brüschhüsli", alert.subject
    assert_includes body, "Verstecktes Formularfeld ausgefüllt"
    assert_includes body, "203.0.113.7"
    assert_includes body, "Anna Muster"
    assert_includes body, "keine Reset-Mail"
    assert_includes body, "nginx"
    assert_includes alert.html_part.body.decoded, "203.0.113.7"
  end

  test "without smtp credentials abuse is dropped silently and alerts nobody" do
    Rails.application.credentials.stubs(:smtp).returns(nil)
    create(:user, email: "target@example.com")

    assert_no_difference -> { ActionMailer::Base.deliveries.size } do
      5.times { request_reset(login: "target@example.com", honeypot: "bot") }
    end
    assert_neutral_confirmation
  end

  test "an unknown login leaves no account counter behind" do
    counter_keys = []
    record_key = ->(event) { counter_keys << event.payload[:key] }

    ActiveSupport::Notifications.subscribed(record_key, "cache_increment.active_support") do
      request_reset(login: "Nobody Here")
    end

    assert_not_empty counter_keys
    assert_no_match(/nobody/i, counter_keys.join(" "))
  end

  # --- Schritt 8: Login-Brute-Force-Backoff (§4 d) --------------------------

  test "a retry before the backoff has passed is rejected without checking the password" do
    user = create(:user, name: "Anna Muster")
    fail_logins(user, 1)
    User.any_instance.expects(:authenticate).never

    log_in("Anna Muster", "correct horse battery")

    assert_throttled
    get root_path

    assert_redirected_to new_session_path
  end

  test "the correct password logs in once the backoff has passed" do
    user = create(:user, name: "Anna Muster")
    fail_logins(user, 1)
    travel 1.second

    log_in("Anna Muster", "correct horse battery")

    assert_redirected_to root_path
  end

  test "a retry by email counts against the same account" do
    user = create(:user, name: "Anna Muster", email: "anna@example.com")
    fail_logins(user, 1)

    log_in("anna@example.com", "correct horse battery")

    assert_throttled
  end

  test "the backoff of one account leaves other accounts alone" do
    anna = create(:user, name: "Anna Muster", email: "anna@example.com")
    create(:user, name: "Beat Muster", email: "beat@example.com")
    fail_logins(anna, 1)

    log_in("Beat Muster", "correct horse battery")

    assert_redirected_to root_path
  end

  test "after many failures the wait is capped at one minute" do
    user = create(:user, name: "Anna Muster")
    fail_logins(user, 80)

    travel 59.seconds
    log_in("Anna Muster", "correct horse battery")

    assert_throttled

    travel 2.seconds
    log_in("Anna Muster", "correct horse battery")

    assert_redirected_to root_path
  end

  test "a rejected retry does not extend the wait" do
    user = create(:user, name: "Anna Muster")
    fail_logins(user, 80)

    travel 30.seconds
    log_in("Anna Muster", "a wrong passphrase")

    assert_throttled

    travel 31.seconds
    log_in("Anna Muster", "correct horse battery")

    assert_redirected_to root_path
  end

  test "a successful login resets the failure count" do
    user = create(:user, name: "Anna Muster")
    fail_logins(user, 80)
    travel 61.seconds
    log_in("Anna Muster", "correct horse battery")

    fail_logins(user, 1)
    travel 1.second
    log_in("Anna Muster", "correct horse battery")

    assert_redirected_to root_path
  end

  test "the failure count expires a day after the last failure" do
    user = create(:user, name: "Anna Muster")
    fail_logins(user, 80)
    travel 1.day + 1.second

    fail_logins(user, 1)
    travel 1.second
    log_in("Anna Muster", "correct horse battery")

    assert_redirected_to root_path
  end

  test "a failed login of a legacy user triggers the backoff as well" do
    user = create(:user, name: "Legacy")
    user.update_columns(password_digest: nil, salt: "s", hashed_password: User.legacy_hash("old secret", "s"))
    fail_logins(user, 1)

    log_in("Legacy", "old secret")

    assert_throttled
  end

  test "a login attempt with an unknown name only touches the address counter" do
    counter_keys = []
    record_key = lambda do |event|
      counter_keys << event.payload[:key] if event.payload[:store] == "ActiveSupport::Cache::MemoryStore"
    end

    ActiveSupport::Notifications.subscribed(record_key, /\Acache_(write|increment)\.active_support\z/) do
      log_in("Nobody Here", "a wrong passphrase")
    end

    assert_not_empty counter_keys
    assert_empty(counter_keys.reject { |key| key.start_with?("rate-limit:") })
  end

  test "the eleventh login attempt from one address within three minutes is rejected" do
    create(:user, name: "Anna Muster")
    10.times { |i| log_in("Nobody #{i}", "a wrong passphrase") }
    User.any_instance.expects(:authenticate).never

    log_in("Anna Muster", "correct horse battery")

    assert_throttled
  end

  test "successful logins count toward the address limit" do
    create(:user, name: "Anna Muster")
    10.times { log_in("Anna Muster", "correct horse battery") }

    log_in("Anna Muster", "correct horse battery")

    assert_throttled
  end

  test "the address limit leaves other addresses alone and lifts after three minutes" do
    create(:user, name: "Anna Muster")
    10.times { |i| log_in("Nobody #{i}", "a wrong passphrase") }

    log_in("Anna Muster", "correct horse battery", ip: "10.0.0.2")

    assert_redirected_to root_path

    travel 3.minutes + 1.second
    log_in("Anna Muster", "correct horse battery")

    assert_redirected_to root_path
  end

  # --- Schritt 9: Schwaches-Passwort-Hinweis (§4 e) -------------------------

  test "a login with a weak password leads to the password advice and records it" do
    user = create(:user, name: "Anna Muster")
    give_weak_password(user, "abcdefg1")

    log_in("Anna Muster", "abcdefg1")

    assert_redirected_to password_advice_path
    assert_in_delta Time.current, user.reload.last_weak_pw_notice_at, 1.second
  end

  test "a login with a strong password goes straight to the calendar" do
    user = create(:user, name: "Anna Muster")

    log_in("Anna Muster", "correct horse battery")

    assert_redirected_to root_path
    assert_nil user.reload.last_weak_pw_notice_at
  end

  test "the password advice is shown at most once a year" do
    user = create(:user, name: "Anna Muster", last_weak_pw_notice_at: 11.months.ago)
    give_weak_password(user, "abcdefg1")

    log_in("Anna Muster", "abcdefg1")

    assert_redirected_to root_path

    travel 1.month + 1.day
    log_in("Anna Muster", "abcdefg1")

    assert_redirected_to password_advice_path
  end

  test "a legacy login with a short password leads to the password advice" do
    user = create(:user, name: "Legacy")
    user.update_columns(password_digest: nil, salt: "s", hashed_password: User.legacy_hash("old", "s"))

    log_in("Legacy", "old")

    assert_redirected_to password_advice_path
  end

  test "a failed login with a weak password does not record the advice" do
    user = create(:user, name: "Anna Muster")
    give_weak_password(user, "abcdefg1")

    log_in("Anna Muster", "abcdefg2")

    assert_response :unprocessable_content
    assert_nil user.reload.last_weak_pw_notice_at
  end

  test "the password advice recommends a longer password and offers the password change" do
    login_as_user

    get password_advice_path

    assert_response :success
    assert_select "h1, h2, legend", text: "Hinweis zum Passwort"
    assert_match "Dieses Passwort ist kürzer als heute empfohlen (mind. 12 Zeichen).", response.body
    assert_match "Das bisherige Passwort funktioniert weiterhin.", response.body
    assert_select "form[action='#{password_path}']" do
      assert_select "input[name='old_password']"
      assert_select "input[name='user[password]']"
      assert_select "input[name='user[password_confirmation]']"
    end
    assert_select "a[href='#{root_path}']", text: "Überspringen, direkt zum Kalender"
    assert_match "Die Frage wird zwischendurch wieder auftauchen.", response.body
  end

  test "a password change from the advice leads to the calendar" do
    user = create(:user, name: "Anna Muster")
    give_weak_password(user, "abcdefg1")
    log_in("Anna Muster", "abcdefg1")

    patch password_path, params: { old_password: "abcdefg1", user: { password: "grüne Tanne im Nebel", password_confirmation: "grüne Tanne im Nebel" } }

    assert_redirected_to root_path
    assert User.authenticate("Anna Muster", "grüne Tanne im Nebel")
  end

  test "the password advice requires a login" do
    get password_advice_path

    assert_redirected_to new_session_path
  end

  private

  def give_weak_password(user, password)
    user.update_columns(password_digest: BCrypt::Password.create(password))
  end

  def log_in(login, password, ip: "127.0.0.1")
    post session_path, params: { name: login, password: password }, env: { "REMOTE_ADDR" => ip }
  end

  def fail_logins(user, count)
    count.times do
      travel 61.seconds
      log_in(user.name, "a wrong passphrase")
    end
  end

  def assert_throttled
    assert_response :too_many_requests
    assert_equal "Zu viele Anmeldeversuche. Bitte warte einen Moment und versuche es dann erneut.", flash[:notice]
  end

  def stub_smtp_credentials
    smtp = Struct.new(:from, :production_host, keyword_init: true)
                 .new(from: "admin@example.com", production_host: "prod.example")
    Rails.application.credentials.stubs(:smtp).returns(smtp)
  end

  def admin_alerts
    ActionMailer::Base.deliveries.select { |mail| mail.to == [ "admin@example.com" ] }
  end

  def complete_reset(token:, password:, confirmation: password)
    patch password_reset_path, params: {
      token: token, password_reset: { password: password, password_confirmation: confirmation }
    }
  end

  def request_reset(login:, dwell: 1.minute, honeypot: "", ip: "127.0.0.1")
    stamp = render_stamp_of_reset_form
    travel dwell
    post password_reset_path,
         params: { antibot_stamp: stamp, password_reset: { login: login, reference: honeypot } },
         env: { "REMOTE_ADDR" => ip }
  end

  def render_stamp_of_reset_form
    get new_password_reset_path
    css_select("[data-antibot-stamp-value]").sole["data-antibot-stamp-value"]
  end

  def assert_neutral_confirmation
    assert_redirected_to new_session_path
    assert_match(/Falls ein Konto existiert/, flash[:notice])
  end
end

# class LoginUserControllerSpecTest < ActionDispatch::IntegrationTest
#   # --- Schritt 16: Nudge-Vorrang-Leiter (§4) --------------------------------
#
#   test "a password login overdue for a passkey nudge shows the passkey suggestion" do
#     user = create(:user, password: "correct horse battery", last_passkey_nudge_at: nil)
#     post session_path, params: { name: user.name, password: "correct horse battery" }
#
#     assert_redirected_to passkey_nudge_path
#   end
#
#   test "a recently nudged login with a weak password shows the password advice" do
#     user = create(:user, password: "weakpass", last_passkey_nudge_at: 1.day.ago,
#                          last_weak_pw_notice_at: nil)
#     post session_path, params: { name: user.name, password: "weakpass" }
#
#     assert_redirected_to password_advice_path
#   end
#
#   test "a recently nudged login with a strong password goes straight to the calendar" do
#     user = create(:user, password: "correct horse battery", last_passkey_nudge_at: 1.day.ago)
#     post session_path, params: { name: user.name, password: "correct horse battery" }
#
#     assert_redirected_to root_path
#   end
#
#   # --- Schritte 12/14: Passkeys (§6) ----------------------------------------
#
#   test "registration options exclude already-registered credentials" do
#     user = login_as_user
#     create(:credential, user: user, external_id: "existing")
#     post passkey_registration_options_path
#
#     assert_response :success
#     assert_includes @response.parsed_body["excludeCredentials"].to_s, "existing"
#   end
#
#   test "a verified registration stores a credential for the user" do
#     user = login_as_user
#     fake = stub(id: "new-cred", public_key: "pk", sign_count: 0)
#     WebAuthn::Credential.stubs(:from_create).returns(stub(verify: true, response: fake))
#
#     assert_difference -> { user.credentials.count }, 1 do
#       post passkey_registration_path, params: { credential: "{}", nickname: "iPhone Stefan" }
#     end
#   end
#
#   test "a verified passwordless assertion starts a session" do
#     user = create(:user, webauthn_id: "handle")
#     create(:credential, user: user, external_id: "cred-1")
#     WebAuthn::Credential.stubs(:from_get).returns(stub(verify: true, id: "cred-1", sign_count: 1))
#
#     post passkey_session_path, params: { credential: "{}" }
#     assert_redirected_to root_path
#   end
#
#   test "the shared account cannot register passkeys" do
#     login_as_user(role: :shared_account, name: "Haus", email: "haus@example.com")
#     post passkey_registration_options_path
#
#     assert_redirected_to root_path
#   end
#
#   # --- Schritt 22: Invite-Annahme (§7) --------------------------------------
#
#   test "accepting an invitation sets the password and logs the guest in" do
#     owner = create(:user, role: :owner)
#     external = ExternalInvitation.create(owner: owner, name: "Gast", email: "gast@example.com", telefon: "")
#     token = external.generate_token_for(:invite)
#
#     patch invitation_path, params: { token: token, invitation: {
#       password: "the guests own passphrase", password_confirmation: "the guests own passphrase"
#     } }
#
#     assert_redirected_to root_path
#     get root_path
#     assert_response :success                       # direkt eingeloggt
#   end
#
#   # --- Schritt 23: Externe-Vermietung im Reservationsformular (§8) ----------
#
#   test "the guest section only appears for the external-use reservation type" do
#     login_as_owner
#     get new_reservation_path(type_of_reservation: Reservation::EXTERNE_NUTZUNG)
#     assert_select "[data-controller~=guest-picker]"
#   end
#
#   test "booking external use for a new guest creates the external and sends an invite" do
#     owner = login_as_owner
#     assert_difference [ -> { User.count }, -> { Reservation.count }, -> { ActionMailer::Base.deliveries.size } ], 1 do
#       post reservations_path, params: { reservation: {
#         start: "2026-08-01T14:00", finish: "2026-08-03T11:00",
#         type_of_reservation: Reservation::EXTERNE_NUTZUNG, is_exclusive: true
#       }, guest: { name: "Familie Neu", email: "neu@example.com", telefon: "079 222 33 44" } }
#     end
#     assert_response :redirect
#     assert Reservation.last.user.external?
#   end
#
#   test "a duplicate guest email is reported with the existing guest's name" do
#     owner = login_as_owner
#     create(:external, name: "Familie Meier", email: "meier@example.com", responsible_user: owner)
#     post reservations_path, params: { reservation: {
#       start: "2026-08-01T14:00", finish: "2026-08-03T11:00",
#       type_of_reservation: Reservation::EXTERNE_NUTZUNG, is_exclusive: true
#     }, guest: { name: "Wer Anders", email: "meier@example.com", telefon: "" } }
#
#     assert_response :unprocessable_entity
#     assert_match "bereits Gast-User Familie Meier zugeordnet", @response.body
#   end
# end
