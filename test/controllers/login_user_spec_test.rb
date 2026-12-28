# frozen_string_literal: true

require "test_helper"
require "webauthn/fake_client"

class LoginUserControllerSpecTest < ActionDispatch::IntegrationTest
  setup { stub_smtp_credentials }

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

  test "completing a reset ends the sessions on other devices" do
    user = create(:user)
    other = user.sessions.create!(user_agent: "other", ip_address: "10.0.0.1")

    complete_reset(token: user.password_reset_token, password: "a fresh long passphrase")

    assert_redirected_to root_path
    assert_not Session.exists?(other.id)
    assert_equal 1, user.sessions.count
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
    create(:user, email: "target@example.com")
    4.times { request_reset(login: "target@example.com", honeypot: "bot") }

    assert_empty admin_alerts

    request_reset(login: "target@example.com", honeypot: "bot")

    assert_equal 1, admin_alerts.size
  end

  test "dropped requests for unknown logins never alert the admin" do
    6.times { request_reset(login: "nobody@example.com", honeypot: "bot") }

    assert_empty admin_alerts
  end

  test "rate limit hits against an account count as abuse" do
    create(:user, email: "target@example.com")
    8.times { |i| request_reset(login: "target@example.com", ip: "10.0.0.#{i}") }

    assert_equal 1, admin_alerts.size
    assert_includes admin_alerts.sole.text_part.body.decoded, "Rate-Limit pro Konto überschritten"
  end

  test "further abuse within the hour raises no second alert" do
    create(:user, email: "target@example.com")
    10.times { request_reset(login: "target@example.com", honeypot: "bot") }

    assert_equal 1, admin_alerts.size
  end

  test "abuse after the cooldown hour alerts the admin again" do
    create(:user, email: "target@example.com")
    5.times { request_reset(login: "target@example.com", honeypot: "bot") }

    travel 1.hour
    5.times { request_reset(login: "target@example.com", honeypot: "bot") }

    assert_equal 2, admin_alerts.size
  end

  test "the alert explains the incidents and what to do next" do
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

  test "the house login with a weak password goes straight to the calendar" do
    house = create(:user, name: "Haus", role: :shared_account)
    give_weak_password(house, "abcdefg1")

    log_in("Haus", "abcdefg1")

    assert_redirected_to root_path
    assert_nil house.reload.last_weak_pw_notice_at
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

  test "the house login cannot open the user list" do
    login_as_user(role: :shared_account)

    get users_path

    assert_access_denied
  end

  test "the house login cannot open any billing page" do
    login_as_user(role: :shared_account)
    member = create(:user)

    [
      abrechnung_index_path,
      abrechnung_jahresstatistik_path,
      abrechnung_detailliste_path,
      abrechnung_benutzer_path(id: member.id),
      abrechnung_jahresstatistik_path(format: :xlsx)
    ].each do |path|
      get path

      assert_access_denied
    end
  end

  test "the house login cannot open the password change" do
    login_as_user(role: :shared_account)

    get edit_password_path

    assert_access_denied
  end

  test "the house login cannot change its password" do
    house = login_as_user(role: :shared_account)

    patch password_path, params: {
      old_password: "correct horse battery",
      user: { password: "the new passphrase", password_confirmation: "the new passphrase" }
    }

    assert_access_denied
    assert User.authenticate(house.name, "correct horse battery")
  end

  test "an owner can still give the house login a new password" do
    house = create(:user, role: :shared_account)
    login_as_owner

    patch user_path(house), params: { user: { password: "a fresh house token", password_confirmation: "a fresh house token" } }

    assert User.authenticate(house.name, "a fresh house token")
  end

  test "the navigation offers the house login only the reservations" do
    login_as_user(role: :shared_account)

    get root_path

    assert_equal %w[Reservationen Abmelden], restricted_and_basic_nav_links
  end

  test "the navigation hides the user list and the billing from externals" do
    owner = create(:user, role: :owner)
    external = create(:user, role: :external, responsible_user: owner)
    log_in(external.name, "correct horse battery")

    get root_path

    assert_equal [ "Reservationen", "Meine Daten", "Abmelden" ], restricted_and_basic_nav_links
  end

  test "the navigation offers members everything" do
    login_as_user

    get root_path

    assert_equal [ "Reservationen", "Abrechnung", "Benutzer", "Meine Daten", "Abmelden" ], restricted_and_basic_nav_links
  end

  test "the local login page offers a login form for a house account" do
    create(:user, name: "haus", role: :shared_account)

    get local_login_path("haus")

    assert_response :success
    assert_select "form[action=?][data-controller~=?]", local_login_path("haus"), "local-login" do
      assert_select "input[type=password][name=?]", "password"
    end
    assert_select "a[href=?]", new_session_path
  end

  test "the local login is not found for an unknown name" do
    get local_login_path("nobody")

    assert_response :not_found

    post local_login_path("nobody"), params: { password: "correct horse battery" }

    assert_response :not_found
  end

  test "the local login is not found for a personal account" do
    owner = create(:user, role: :owner)
    member = create(:user, role: :member)
    external = create(:user, role: :external, responsible_user: owner)

    [ owner, member, external ].each do |user|
      get local_login_path(user.name)

      assert_response :not_found

      post local_login_path(user.name), params: { password: "correct horse battery" }

      assert_response :not_found
    end
    get root_path

    assert_redirected_to new_session_path
  end

  test "the house token logs in and leads to the calendar" do
    create(:user, name: "haus", role: :shared_account, password: "a long random house token")

    log_in_locally("haus", "a long random house token")

    assert_redirected_to root_path
    get root_path

    assert_response :success
  end

  test "a wrong house token is rejected without a session" do
    create(:user, name: "haus", role: :shared_account, password: "a long random house token")

    log_in_locally("haus", "a wrong house token")

    assert_response :unprocessable_content
    assert_select "form[action=?]", local_login_path("haus")
    get root_path

    assert_redirected_to new_session_path
  end

  test "a wrong house token triggers the login backoff" do
    create(:user, name: "haus", role: :shared_account, password: "a long random house token")
    log_in_locally("haus", "a wrong house token")
    User.any_instance.expects(:authenticate).never

    log_in_locally("haus", "a long random house token")

    assert_throttled
  end

  test "the local login offers no password advice" do
    house = create(:user, name: "haus", role: :shared_account)
    give_weak_password(house, "abcdefg1")

    log_in_locally("haus", "abcdefg1")

    assert_redirected_to root_path
  end

  test "passkey registration requires a login" do
    get new_passkey_registration_path, as: :json

    assert_redirected_to new_session_path

    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    assert_redirected_to new_session_path
  end

  test "the house login cannot register a passkey" do
    login_as_user(role: :shared_account)
    WebAuthn::RelyingParty.any_instance.expects(:verify_registration).never

    get new_passkey_registration_path, as: :json

    assert_access_denied

    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    assert_access_denied
    assert_equal 0, Passkey.count
  end

  test "the first registration options give the user a lasting webauthn handle" do
    user = login_as_user

    first = request_registration_options
    second = request_registration_options

    assert_predicate user.reload.webauthn_id, :present?
    assert_equal user.webauthn_id, first.dig("user", "id")
    assert_equal user.webauthn_id, second.dig("user", "id")
  end

  test "the registration options ask for a discoverable, verified passkey for this site" do
    login_as_user(name: "Anna Muster")

    options = request_registration_options

    assert_equal({ "id" => "www.example.com", "name" => "Brüschhüsli" }, options["rp"])
    assert_equal "Anna Muster", options.dig("user", "name")
    assert_equal "Anna Muster", options.dig("user", "displayName")
    assert_equal "required", options.dig("authenticatorSelection", "residentKey")
    assert_equal "required", options.dig("authenticatorSelection", "userVerification")
    assert_equal "none", options["attestation"]
    assert_predicate options["challenge"], :present?
  end

  test "the relying party id leaves out the port" do
    host! "brueschhuesli.test:3000"
    login_as_user

    assert_equal "brueschhuesli.test", request_registration_options.dig("rp", "id")
  end

  test "the registration options exclude the user's own passkeys only" do
    user = login_as_user
    create(:passkey, user: user, external_id: "own-credential")
    create(:passkey, external_id: "someone-elses-credential")

    excluded = request_registration_options["excludeCredentials"].pluck("id")

    assert_equal [ "own-credential" ], excluded
  end

  test "a verified registration stores the passkey" do
    user = login_as_user
    request_registration_options
    accept_registration(id: "new-credential", public_key: "raw cose key".b, sign_count: 7)

    post passkey_registration_path, params: { credential: browser_credential, nickname: "Annas iPhone" }, as: :json

    assert_response :created
    passkey = user.passkeys.sole

    assert_equal({ "id" => passkey.id, "nickname" => "Annas iPhone" }, response.parsed_body)
    assert_equal "new-credential", passkey.external_id
    assert_equal "raw cose key".b, Base64.urlsafe_decode64(passkey.public_key)
    assert_equal 7, passkey.sign_count
  end

  test "the registration is verified against the issued challenge and requires user verification" do
    login_as_user
    issued = request_registration_options["challenge"]
    WebAuthn::RelyingParty.any_instance.expects(:verify_registration)
                          .with(anything, issued, user_verification: true)
                          .returns(verified_credential)

    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    assert_response :created
  end

  test "a registration challenge can be used only once" do
    user = login_as_user
    request_registration_options
    accept_registration(id: "first-credential")
    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    accept_registration(id: "replayed-credential")
    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    assert_registration_rejected
    assert_equal [ "first-credential" ], user.passkeys.pluck(:external_id)
  end

  test "a registration without requested options is rejected unverified" do
    login_as_user
    WebAuthn::RelyingParty.any_instance.expects(:verify_registration).never

    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    assert_registration_rejected
  end

  test "a registration that fails verification is rejected and uses up the challenge" do
    user = login_as_user
    request_registration_options
    WebAuthn::RelyingParty.any_instance.stubs(:verify_registration).raises(WebAuthn::ChallengeVerificationError)

    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    assert_registration_rejected

    accept_registration(id: "late-credential")
    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    assert_registration_rejected
    assert_empty user.passkeys
  end

  test "a passkey already registered elsewhere is rejected" do
    create(:passkey, external_id: "taken-credential")
    user = login_as_user
    request_registration_options
    accept_registration(id: "taken-credential")

    post passkey_registration_path, params: { credential: browser_credential, nickname: "iPhone" }, as: :json

    assert_registration_rejected
    assert_empty user.passkeys
  end

  test "a registration whose raw id contradicts its id is rejected" do
    user = login_as_user
    credential = device_credential.merge("rawId" => Base64.urlsafe_encode64("another credential", padding: false))

    post passkey_registration_path, params: { credential: credential, nickname: "iPhone" }, as: :json

    assert_registration_rejected
    assert_empty user.passkeys
  end

  test "a registration with an unreadable attestation is rejected" do
    user = login_as_user
    credential = device_credential.deep_merge("response" => { "attestationObject" => Base64.urlsafe_encode64("not cbor") })

    post passkey_registration_path, params: { credential: credential, nickname: "iPhone" }, as: :json

    assert_registration_rejected
    assert_empty user.passkeys
  end

  test "without a nickname the passkey is named after the device" do
    login_as_user

    {
      "Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) AppleWebKit/605.1.15" => "iPhone",
      "Mozilla/5.0 (iPad; CPU OS 18_2 like Mac OS X) AppleWebKit/605.1.15" => "iPad",
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15" => "Mac",
      "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36" => "Android",
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36" => "Windows",
      "curl/8.7.1" => "Passkey"
    }.each_with_index do |(user_agent, nickname), index|
      assert_equal nickname, register_without_nickname(user_agent, "credential-#{index}").nickname, user_agent
    end
  end

  test "members see the user list without any actions" do
    login_as_user
    other = create(:user)

    get users_path

    assert_select "td", other.name
    assert_select "th", text: "Aktionen", count: 0
    assert_select "a[href=?]", edit_user_path(other), count: 0
    assert_select "a[href=?]", user_path(other), count: 0
    assert_select "a[href=?]", abrechnung_benutzer_path(id: other.id), count: 0
    assert_select "a[href=?]", new_user_path, count: 0
  end

  test "owners see the actions on the user list" do
    login_as_owner
    other = create(:user)

    get users_path

    assert_select "a[href=?]", edit_user_path(other)
    assert_select "a[href=?][data-turbo-method=delete]", user_path(other)
    assert_select "a[href=?]", abrechnung_benutzer_path(id: other.id)
    assert_select "a[href=?]", new_user_path, text: "Benutzer hinzufügen"
  end

  test "the user list no longer links to the password change" do
    login_as_owner

    get users_path

    assert_select "a[href=?]", edit_password_path, count: 0
  end

  test "only owners edit user records, not even their own" do
    member = login_as_user(password: "the member passphrase")

    get edit_user_path(member)

    assert_access_denied

    patch user_path(member), params: { user: { telefon: "079", password: "a new passphrase", password_confirmation: "a new passphrase" } }

    assert_access_denied
    assert_nil member.reload.telefon
    assert User.authenticate(member.name, "the member passphrase")
  end

  test "the account page requires a login" do
    get account_path

    assert_redirected_to new_session_path
  end

  test "the house login has no account page" do
    house = login_as_user(role: :shared_account)

    get account_path

    assert_access_denied

    patch account_path, params: { user: { telefon: "079" } }

    assert_access_denied
    assert_nil house.reload.telefon
  end

  test "the account page shows the own data without password or role" do
    user = login_as_user(name: "Anna", email: "anna@example.com")
    user.update!(telefon: "079 123 45 67")

    get account_path

    assert_response :success
    assert_select "h1", "Meine Daten"
    assert_select "form[action=?]", account_path do
      assert_select "input[name=?][value=?]", "user[name]", "Anna"
      assert_select "input[name=?][value=?]", "user[email]", "anna@example.com"
      assert_select "input[name=?][value=?]", "user[telefon]", "079 123 45 67"
      assert_select "input[type=password]", count: 0
      assert_select "[name=?]", "user[role]", count: 0
    end
  end

  test "the account page links to the password change and, hidden, to the passkeys" do
    login_as_user

    get account_path

    assert_select "a[href=?]", edit_password_path, text: "Passwort ändern"
    assert_hidden_link passkeys_path, text: "Passkeys verwalten"
  end

  test "a user updates their own data, the name included" do
    user = login_as_user(name: "Anna", password: "the anna passphrase")

    patch account_path, params: { user: { name: "Anna Muster", email: "anna.muster@example.com", telefon: "079" } }

    assert_redirected_to account_path
    assert_equal "Angaben gespeichert.", flash[:notice]
    assert_equal [ "Anna Muster", "anna.muster@example.com", "079" ], user.reload.values_at(:name, :email, :telefon)
    assert User.authenticate("Anna Muster", "the anna passphrase")
  end

  test "the account page ignores a submitted role or password" do
    user = login_as_user(password: "the member passphrase")

    patch account_path, params: { user: { telefon: "079", role: "owner", password: "a new passphrase", password_confirmation: "a new passphrase" } }

    assert_equal "079", user.reload.telefon
    assert_predicate user, :member?
    assert User.authenticate(user.name, "the member passphrase")
  end

  test "invalid data on the account page is rejected" do
    user = login_as_user(email: "anna@example.com")
    create(:user, name: "Taken")

    patch account_path, params: { user: { name: "Taken", email: "" } }

    assert_response :unprocessable_content
    assert_select "#error_explanation"
    assert_equal "anna@example.com", user.reload.email
  end

  test "the passkey list requires a login" do
    get passkeys_path

    assert_redirected_to new_session_path
  end

  test "the house login has no passkey list and cannot touch passkeys" do
    login_as_user(role: :shared_account)
    passkey = create(:passkey, nickname: "Annas iPhone")

    get passkeys_path

    assert_access_denied

    patch passkey_path(passkey), params: { passkey: { nickname: "Haus" } }

    assert_access_denied

    delete passkey_path(passkey)

    assert_access_denied
    assert_equal "Annas iPhone", passkey.reload.nickname
  end

  test "the passkey list shows the own passkeys with their dates" do
    user = login_as_user
    travel_to Time.zone.local(2026, 12, 1, 10) do
      create(:passkey, user: user, nickname: "Annas iPhone")
      create(:passkey, user: user, nickname: "Laptop", last_used_at: Time.zone.local(2026, 12, 20, 18))
    end
    create(:passkey, nickname: "Fremdes Handy")

    get passkeys_path

    assert_response :success
    assert_select "input[name=?][value=?]", "passkey[nickname]", "Annas iPhone"
    assert_select "input[name=?][value=?]", "passkey[nickname]", "Laptop"
    assert_select "input[value=?]", "Fremdes Handy", count: 0
    assert_match "01.12.2026", response.body
    assert_match "20.12.2026", response.body
    assert_match "noch nie", response.body
  end

  test "the add button is rendered hidden until the browser proves passkey support" do
    login_as_user

    get passkeys_path

    assert_select "button[hidden], [hidden] button", text: "Passkey hinzufügen"
  end

  test "renaming a passkey" do
    user = login_as_user
    passkey = create(:passkey, user: user, nickname: "Mac")

    patch passkey_path(passkey), params: { passkey: { nickname: "Büro-Laptop" } }

    assert_redirected_to passkeys_path
    assert_equal "Passkey umbenannt.", flash[:notice]
    assert_equal "Büro-Laptop", passkey.reload.nickname
  end

  test "a blank or overlong nickname is rejected" do
    user = login_as_user
    passkey = create(:passkey, user: user, nickname: "Mac")

    [ "", "x" * 256 ].each do |nickname|
      patch passkey_path(passkey), params: { passkey: { nickname: nickname } }

      assert_response :unprocessable_content
      assert_equal "Mac", passkey.reload.nickname
    end
  end

  test "renaming changes nothing but the nickname" do
    user = login_as_user
    passkey = create(:passkey, user: user, external_id: "the-credential", sign_count: 3)

    patch passkey_path(passkey), params: { passkey: { nickname: "Laptop", external_id: "forged", sign_count: 0, user_id: create(:user).id } }

    passkey.reload

    assert_equal [ "the-credential", 3, user ], [ passkey.external_id, passkey.sign_count, passkey.user ]
  end

  test "removing a passkey" do
    user = login_as_user
    passkey = create(:passkey, user: user)

    delete passkey_path(passkey)

    assert_redirected_to passkeys_path
    assert_equal "Passkey entfernt.", flash[:notice]
    assert_not Passkey.exists?(passkey.id)
  end

  test "removing asks first and says the passkey stays on the device" do
    user = login_as_user
    create(:passkey, user: user, nickname: "Annas iPhone")

    get passkeys_path

    assert_select "[data-turbo-confirm*=?][data-turbo-confirm*=?]", "Annas iPhone", "Schlüsselbund"
  end

  test "another user's passkey can neither be renamed nor removed" do
    login_as_user
    passkey = create(:passkey, nickname: "Fremdes Handy")

    patch passkey_path(passkey), params: { passkey: { nickname: "Meins" } }

    assert_response :not_found

    delete passkey_path(passkey)

    assert_response :not_found
    assert_equal "Fremdes Handy", passkey.reload.nickname
  end

  test "the own password form points to passkeys, hidden until the browser supports them" do
    login_as_user

    get edit_password_path

    assert_hidden_link passkeys_path, text: /Passkey/
  end

  test "only the own password form mentions passkeys" do
    owner = login_as_owner

    [ new_user_path, edit_user_path(owner), edit_password_reset_path(token: owner.password_reset_token) ].each do |path|
      get path

      assert_select "a[href=?]", passkeys_path, { count: 0 }, path
    end
  end

  test "the reservation overview requires a login" do
    get account_reservations_path

    assert_redirected_to new_session_path
  end

  test "the house login has no reservation overview" do
    login_as_user(role: :shared_account)

    get account_reservations_path

    assert_access_denied
  end

  test "externals have no reservation overview" do
    external = create(:user, role: :external, responsible_user: create(:user, role: :owner))
    log_in(external.name, "correct horse battery")

    get account_reservations_path

    assert_access_denied

    get account_path

    assert_select "a[href=?]", account_reservations_path, count: 0
  end

  test "the account page links to the reservation overview of owners and members" do
    %i[owner member].each do |role|
      login_as_user(name: "#{role} user", email: "#{role}@example.com", role: role)

      get account_path

      assert_select "a[href=?]", account_reservations_path, { text: "Meine Reservationen" }, role
    end
  end

  test "the reservation overview lists upcoming reservations soonest first, then past ones latest first" do
    user = login_as_user
    reserve(user, "2026-03-01 10:00", "2026-03-02 10:00")
    reserve(user, "2026-08-01 10:00", "2026-08-02 10:00")
    reserve(user, "2026-05-01 10:00", "2026-05-02 10:00")
    reserve(user, "2026-07-01 10:00", "2026-07-02 10:00")

    travel_to(at("2026-06-15 12:00")) { get account_reservations_path }

    assert_response :success
    assert_select "h1", "Meine Reservationen"
    assert_appear_in_order "Laufend und kommend", "01.07.2026 10:00", "01.08.2026 10:00",
                           "Vergangen", "01.05.2026 10:00", "01.03.2026 10:00"
  end

  test "the reservation overview shows period, type and comment but no costs" do
    user = login_as_user
    create(:reservation, user: user, start: at("2026-07-01 10:00"), finish: at("2026-07-04 10:00"),
                         type_of_reservation: Reservation::FERIENAUFENTHALT, is_exclusive: true, comment: "Mit Grosseltern")

    travel_to(at("2026-06-15 12:00")) { get account_reservations_path }

    assert_match "01.07.2026 10:00", response.body
    assert_match "04.07.2026 10:00", response.body
    assert_match "Ferienaufenthalt, exklusiv", response.body
    assert_match "Mit Grosseltern", response.body
    assert_no_match(/\d\.-/, response.body)
  end

  test "the reservation overview offers no way to edit" do
    user = login_as_user
    reservation = reserve(user, "2026-07-01 10:00", "2026-07-02 10:00")

    travel_to(at("2026-06-15 12:00")) { get account_reservations_path }

    assert_select "a[href=?]", edit_reservation_path(reservation), count: 0
    assert_select "a[href=?]", reservation_path(reservation), count: 0
  end

  test "the reservation overview says so when there is nothing to list" do
    login_as_user

    get account_reservations_path

    assert_response :success
    assert_match "Keine Reservationen.", response.body
  end

  test "the login name field offers passkeys to the autofill of the browser" do
    get new_session_path

    assert_select "input[name=name][autocomplete=?]", "username webauthn"
  end

  test "the passkey login button stays hidden until the browser proves support" do
    get new_session_path

    assert_select "button[hidden], [hidden] button", text: "Mit Passkey anmelden"
  end

  test "the passkey login options need no login and accept any passkey of this site with user verification" do
    get new_passkey_session_path, as: :json

    assert_response :success
    options = response.parsed_body

    assert_predicate options["challenge"], :present?
    assert_equal "www.example.com", options["rpId"]
    assert_equal "required", options["userVerification"]
    assert_empty options.fetch("allowCredentials", [])
  end

  test "a passkey logs its user in and leads to the calendar" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)

    log_in_with_passkey(assertion(device: device, user: anna))

    assert_response :success
    assert_equal({ "redirect" => root_path }, response.parsed_body)
    assert_equal 1, anna.sessions.count

    get root_path

    assert_response :success
  end

  test "a passkey login records when the passkey was last used and its new signature counter" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    passkey = save_passkey(device: device, user: anna)
    counter_at_registration = passkey.sign_count

    travel_to(at("2026-12-27 18:30")) { log_in_with_passkey(assertion(device: device, user: anna)) }

    assert_equal at("2026-12-27 18:30"), passkey.reload.last_used_at
    assert_operator passkey.sign_count, :>, counter_at_registration
  end

  test "a passkey answer logs in only once" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    answer = assertion(device: device, user: anna)
    log_in_with_passkey(answer)
    delete session_path

    log_in_with_passkey(answer)

    assert_passkey_login_rejected
  end

  test "a passkey answering an outdated challenge is rejected" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    outdated_challenge = request_login_challenge
    request_login_challenge

    log_in_with_passkey(assertion(device: device, user: anna, challenge: outdated_challenge))

    assert_passkey_login_rejected
  end

  test "a passkey login without requested options is rejected" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    answer = assertion(device: device, user: anna)
    reset!

    log_in_with_passkey(answer)

    assert_passkey_login_rejected
  end

  test "a passkey answer without user verification is rejected" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)

    log_in_with_passkey(assertion(device: device, user: anna, user_verified: false))

    assert_passkey_login_rejected
  end

  test "a passkey answer collected on another site is rejected" do
    anna = create(:user, name: "Anna Muster")
    authenticator = WebAuthn::FakeAuthenticator.new
    save_passkey(device: new_device(authenticator: authenticator), user: anna)
    phishing_page = new_device(origin: "http://evil.example", authenticator: authenticator)

    log_in_with_passkey(assertion(device: phishing_page, user: anna, rp_id: "www.example.com"))

    assert_passkey_login_rejected
  end

  test "a passkey answer claiming the user handle of someone else is rejected" do
    anna = create(:user, name: "Anna Muster")
    bert = create(:user, name: "Bert Beispiel")
    device = new_device
    save_passkey(device: device, user: anna)
    bert.ensure_webauthn_id

    log_in_with_passkey(assertion(device: device, user: bert))

    assert_passkey_login_rejected
    assert_equal 0, bert.sessions.count
  end

  test "a passkey of a user who may no longer use passkeys is rejected" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    anna.update!(role: :shared_account)

    log_in_with_passkey(assertion(device: device, user: anna))

    assert_passkey_login_rejected
  end

  test "a passkey removed from the account is answered with not found and a hint" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna).destroy!

    log_in_with_passkey(assertion(device: device, user: anna))

    assert_response :not_found
    assert_equal({ "error" => "Dieser Passkey ist nicht mehr gültig. Bitte mit Passwort anmelden." }, response.parsed_body)
    assert_equal 0, Session.count
  end

  test "a passkey login request without a credential is a bad request" do
    request_login_challenge

    post passkey_session_path, params: {}, as: :json

    assert_response :bad_request
  end

  test "a passkey answer whose raw id contradicts its id is rejected" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    answer = assertion(device: device, user: anna)

    log_in_with_passkey(answer.merge("rawId" => Base64.urlsafe_encode64("another credential", padding: false)))

    assert_passkey_login_rejected
  end

  test "a passkey answer whose raw id is not base64 is rejected" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    answer = assertion(device: device, user: anna)

    log_in_with_passkey(answer.merge("rawId" => "not base64!"))

    assert_passkey_login_rejected
  end

  test "a passkey answer with unreadable client data is rejected" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    answer = assertion(device: device, user: anna)

    log_in_with_passkey(answer.deep_merge("response" => { "clientDataJSON" => Base64.urlsafe_encode64("not json") }))

    assert_passkey_login_rejected
  end

  test "failed passkey logins leave the password backoff alone" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    freeze_time

    log_in_with_passkey(assertion(device: device, user: anna, user_verified: false))
    log_in("Anna Muster", "correct horse battery")

    assert_redirected_to root_path
  end

  test "the eleventh passkey login from one address within three minutes is rejected" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    10.times { log_in_with_passkey(assertion(device: device, user: anna)) }

    log_in_with_passkey(assertion(device: device, user: anna))

    assert_response :too_many_requests
    assert_equal({ "error" => "Zu viele Anmeldeversuche. Bitte warte einen Moment und versuche es dann erneut." },
                 response.parsed_body)
  end

  test "passkey logins and password logins count against separate address limits" do
    anna = create(:user, name: "Anna Muster")
    device = new_device
    save_passkey(device: device, user: anna)
    10.times { log_in("Anna Muster", "correct horse battery", ip: "10.0.0.1") }

    log_in_with_passkey(assertion(device: device, user: anna), ip: "10.0.0.1")

    assert_response :success

    10.times { log_in_with_passkey(assertion(device: device, user: anna), ip: "10.0.0.2") }
    log_in("Anna Muster", "correct horse battery", ip: "10.0.0.2")

    assert_redirected_to root_path
  end

  test "the password forms carry an empty passkey support field for the browser to fill" do
    user = login_as_user

    [ edit_password_path, password_advice_path, edit_password_reset_path(token: user.password_reset_token) ].each do |path|
      get path

      fields = css_select("form input[type=hidden][name=passkeys_supported]")

      assert_equal 1, fields.size, path
      assert_empty fields.first["value"].to_s, path
    end
  end

  test "a password change in a browser with passkey support offers a passkey next" do
    login_as_user(password: "the old passphrase")

    change_password(from: "the old passphrase", to: "a fresh long passphrase", passkeys_supported: "1")

    assert_redirected_to passkey_nudge_path
    assert_equal "Passwort geändert", flash[:notice]
  end

  test "a password change without passkey support goes straight to the calendar" do
    login_as_user(password: "the old passphrase")

    change_password(from: "the old passphrase", to: "a fresh long passphrase", passkeys_supported: "")

    assert_redirected_to root_path
  end

  test "a password change of a user who already has a passkey goes straight to the calendar" do
    user = login_as_user(password: "the old passphrase")
    create(:passkey, user: user)

    change_password(from: "the old passphrase", to: "a fresh long passphrase", passkeys_supported: "1")

    assert_redirected_to root_path
  end

  test "completing a reset in a browser with passkey support offers a passkey to the logged in user" do
    user = create(:user)

    complete_reset(token: user.password_reset_token, password: "a fresh long passphrase", passkeys_supported: "1")

    assert_redirected_to passkey_nudge_path
    assert_equal "Passwort gesetzt.", flash[:notice]
    follow_redirect!

    assert_response :success
  end

  test "completing a reset of a user who already has a passkey goes straight to the calendar" do
    user = create(:user)
    create(:passkey, user: user)

    complete_reset(token: user.password_reset_token, password: "a fresh long passphrase", passkeys_supported: "1")

    assert_redirected_to root_path
  end

  test "completing a reset of the house login goes straight to the calendar" do
    house = create(:user, role: :shared_account)

    complete_reset(token: house.password_reset_token, password: "a fresh long passphrase", passkeys_supported: "1")

    assert_redirected_to root_path
  end

  test "the passkey offer requires a login" do
    get passkey_nudge_path

    assert_redirected_to new_session_path
  end

  test "the house login gets no passkey offer" do
    login_as_user(role: :shared_account)

    get passkey_nudge_path

    assert_access_denied
  end

  test "the passkey offer explains passkeys and lets the user skip to the calendar" do
    login_as_user

    get passkey_nudge_path

    assert_response :success
    assert_select "h1, h2, legend", text: "Passkey einrichten?"
    assert_match "Noch einfacher und sicherer als ein Passwort: " \
                 "Anmelden per Fingerabdruck, Gesichtserkennung oder Geräte-Code.", response.body
    assert_match "Das Passwort bleibt gültig.", response.body
    assert_select "a[href=?]", root_path, text: "Überspringen, direkt zum Kalender"
  end

  test "the passkey offer registers through a hidden button and then leads to the calendar" do
    login_as_user

    get passkey_nudge_path

    assert_select "[hidden][data-controller=passkey-registration]" \
                  "[data-passkey-registration-options-url-value=?][data-passkey-registration-url-value=?]" \
                  "[data-passkey-registration-redirect-url-value=?]",
                  new_passkey_registration_path, passkey_registration_path, root_path do
      assert_select "button", text: "Passkey einrichten"
    end
  end

  test "the login form carries an empty passkey support field for the browser to fill" do
    get new_session_path

    fields = css_select("form[action='#{session_path}'] input[type=hidden][name=passkeys_supported]")

    assert_equal 1, fields.size
    assert_empty fields.first["value"].to_s
  end

  test "a password login in a browser with passkey support offers a passkey and records it" do
    user = create(:user, name: "Anna Muster")

    log_in("Anna Muster", "correct horse battery", passkeys_supported: "1")

    assert_redirected_to passkey_nudge_path
    assert_nil flash[:notice]
    assert_in_delta Time.current, user.reload.last_passkey_nudge_at, 1.second
  end

  test "a password login without passkey support goes straight to the calendar" do
    user = create(:user, name: "Anna Muster")

    log_in("Anna Muster", "correct horse battery", passkeys_supported: "")

    assert_redirected_to root_path
    assert_nil user.reload.last_passkey_nudge_at
  end

  test "a password login of a user who already has a passkey goes straight to the calendar" do
    user = create(:user, name: "Anna Muster")
    create(:passkey, user: user)

    log_in("Anna Muster", "correct horse battery", passkeys_supported: "1")

    assert_redirected_to root_path
    assert_nil user.reload.last_passkey_nudge_at
  end

  test "the house login is never offered a passkey" do
    house = create(:user, name: "Haus", role: :shared_account)

    log_in("Haus", "correct horse battery", passkeys_supported: "1")

    assert_redirected_to root_path
    assert_nil house.reload.last_passkey_nudge_at
  end

  test "the passkey offer after a password login is shown at most every 60 days" do
    create(:user, name: "Anna Muster", last_passkey_nudge_at: 59.days.ago)

    log_in("Anna Muster", "correct horse battery", passkeys_supported: "1")

    assert_redirected_to root_path

    travel 1.day + 1.minute
    log_in("Anna Muster", "correct horse battery", passkeys_supported: "1")

    assert_redirected_to passkey_nudge_path
  end

  test "a legacy login in a browser with passkey support offers a passkey" do
    user = create(:user, name: "Legacy")
    user.update_columns(password_digest: nil, salt: "s", hashed_password: User.legacy_hash("old", "s"))

    log_in("Legacy", "old", passkeys_supported: "1")

    assert_redirected_to passkey_nudge_path
  end

  test "a failed login does not record the passkey offer" do
    user = create(:user, name: "Anna Muster")

    log_in("Anna Muster", "a wrong passphrase", passkeys_supported: "1")

    assert_response :unprocessable_content
    assert_nil user.reload.last_passkey_nudge_at
  end

  test "a login due for both offers a passkey first and leaves the password advice for the next login" do
    user = create(:user, name: "Anna Muster")
    give_weak_password(user, "abcdefg1")

    log_in("Anna Muster", "abcdefg1", passkeys_supported: "1")

    assert_redirected_to passkey_nudge_path
    assert_nil user.reload.last_weak_pw_notice_at

    log_in("Anna Muster", "abcdefg1", passkeys_supported: "1")

    assert_redirected_to password_advice_path
    assert_predicate user.reload.last_weak_pw_notice_at, :present?
  end

  test "a password change offers a passkey even shortly after the last offer and records it again" do
    user = login_as_user(password: "the old passphrase")
    user.update_columns(last_passkey_nudge_at: 1.day.ago)

    change_password(from: "the old passphrase", to: "a fresh long passphrase", passkeys_supported: "1")

    assert_redirected_to passkey_nudge_path
    assert_in_delta Time.current, user.reload.last_passkey_nudge_at, 1.second
  end

  test "after a reset has offered a passkey the next password login goes straight to the calendar" do
    user = create(:user, name: "Anna Muster")
    complete_reset(token: user.password_reset_token, password: "a fresh long passphrase", passkeys_supported: "1")

    assert_redirected_to passkey_nudge_path

    delete session_path
    log_in("Anna Muster", "a fresh long passphrase", passkeys_supported: "1")

    assert_redirected_to root_path
  end

  test "a password change without the passkey offer leaves its record alone" do
    user = login_as_user(password: "the old passphrase")

    change_password(from: "the old passphrase", to: "a fresh long passphrase", passkeys_supported: "")

    assert_nil user.reload.last_passkey_nudge_at
  end

  private

  def change_password(from:, to:, passkeys_supported:)
    patch password_path, params: {
      old_password: from, passkeys_supported: passkeys_supported,
      user: { password: to, password_confirmation: to }
    }
  end

  def reserve(user, start, finish)
    create(:reservation, user: user, start: at(start), finish: at(finish))
  end

  def assert_appear_in_order(*texts)
    positions = texts.map { |text| response.body.index(text) }

    assert_not_includes positions, nil, "missing one of #{texts.inspect}"
    assert_equal positions.sort, positions, "expected in this order: #{texts.inspect}"
  end

  def assert_hidden_link(href, text:)
    assert_select "a[href=?][hidden], [hidden] a[href=?]", href, href, text: text
  end

  def new_device(origin: "http://www.example.com", authenticator: WebAuthn::FakeAuthenticator.new)
    WebAuthn::FakeClient.new(origin, authenticator: authenticator, encoding: :base64url)
  end

  def save_passkey(device:, user:)
    relying_party = WebAuthn::RelyingParty.new(id: "www.example.com", allowed_origins: [ "http://www.example.com" ])
    challenge = relying_party.options_for_registration(user: { id: user.ensure_webauthn_id, name: user.name }).challenge
    credential = relying_party.verify_registration(device.create(challenge: challenge, user_verified: true), challenge)
    user.passkeys.create!(external_id: credential.id, public_key: credential.public_key,
                          sign_count: credential.sign_count, nickname: "iPhone")
  end

  def request_login_challenge
    get new_passkey_session_path, as: :json
    response.parsed_body["challenge"]
  end

  def assertion(device:, user:, challenge: request_login_challenge, user_verified: true, **)
    device.get(challenge: challenge, user_handle: Base64.urlsafe_decode64(user.webauthn_id),
               user_verified: user_verified, **)
  end

  def log_in_with_passkey(assertion, ip: "127.0.0.1")
    post passkey_session_path, params: { credential: assertion }, as: :json, env: { "REMOTE_ADDR" => ip }
  end

  def assert_passkey_login_rejected
    assert_response :unprocessable_content
    assert_equal({ "error" => "Die Anmeldung mit Passkey ist fehlgeschlagen." }, response.parsed_body)
    assert_equal 0, Session.count
  end

  def request_registration_options
    get new_passkey_registration_path, as: :json

    assert_response :success
    response.parsed_body
  end

  def browser_credential
    { "id" => "from-the-browser", "type" => "public-key", "response" => {} }
  end

  def device_credential
    new_device.create(challenge: request_registration_options["challenge"], user_verified: true)
  end

  def verified_credential(id: "new-credential", public_key: "raw cose key".b, sign_count: 0)
    stub(id: id, public_key: Base64.urlsafe_encode64(public_key, padding: false), sign_count: sign_count)
  end

  def accept_registration(**)
    WebAuthn::RelyingParty.any_instance.stubs(:verify_registration).returns(verified_credential(**))
  end

  def register_without_nickname(user_agent, external_id)
    request_registration_options
    accept_registration(id: external_id)
    post passkey_registration_path, params: { credential: browser_credential },
                                    headers: { "User-Agent" => user_agent }, as: :json

    assert_response :created
    Passkey.find_by!(external_id: external_id)
  end

  def assert_registration_rejected
    assert_response :unprocessable_content
    assert_equal({ "error" => "Der Passkey konnte nicht registriert werden." }, response.parsed_body)
  end

  def log_in_locally(name, token)
    post local_login_path(name), params: { password: token }
  end

  def restricted_and_basic_nav_links
    shown = css_select(".site-nav__menu a").map { |link| link.text.strip }
    shown & [ "Reservationen", "Abrechnung", "Benutzer", "Passwort ändern", "Meine Daten", "Abmelden" ]
  end

  def assert_access_denied
    assert_redirected_to root_path
    assert_equal "Dazu hast du keine Berechtigung.", flash[:notice]
  end

  def give_weak_password(user, password)
    user.update_columns(password_digest: BCrypt::Password.create(password))
  end

  def log_in(login, password, ip: "127.0.0.1", passkeys_supported: "")
    post session_path, params: { name: login, password: password, passkeys_supported: passkeys_supported },
                       env: { "REMOTE_ADDR" => ip }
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

  def admin_alerts
    ActionMailer::Base.deliveries.select { |mail| mail.to == [ "admin@example.com" ] }
  end

  def complete_reset(token:, password:, confirmation: password, passkeys_supported: "")
    patch password_reset_path, params: {
      token: token, passkeys_supported: passkeys_supported,
      password_reset: { password: password, password_confirmation: confirmation }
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
