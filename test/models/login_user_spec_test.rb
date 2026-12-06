# frozen_string_literal: true

# Spec-Tests — Vorhaben 5, Modell-/Service-Schicht.
# Aktiviert schrittweise: Mindestlänge (§4, Schritt 2), Reset-Token (§3,
# Schritt 3), Login-Wert auflösen (§3, Schritt 5), Login-Backoff (§4 d, Schritt 8), Passwort-Stärke-Prädikat (§4 e, Schritt 9), Credential-Modell
# (§6, Schritt 11), Externen-Aktivität (§9, Schritt 18), ExternalInvitation +
# Invite-Token (§7, Schritt 21). Noch nicht aktivierte Tests bleiben
# auskommentiert.

require "test_helper"

class LoginUserModelSpecTest < ActiveSupport::TestCase
  # --- Schritt 2: Passwort-Mindestlänge (§4) --------------------------------

  test "a password shorter than 12 characters is rejected when set" do
    user = build(:user, password: "short", password_confirmation: "short")

    assert_not user.valid?
    assert_includes user.errors[:password], "ist zu kurz (weniger als 12 Zeichen)"
  end

  test "a passphrase of at least 12 characters is accepted" do
    user = build(:user, password: "correct horse battery", password_confirmation: "correct horse battery")

    assert_predicate user, :valid?
  end

  test "leaving the password blank on update keeps the existing one" do
    user = create(:user, password: "correct horse battery")
    user.update!(telefon: "079 000 00 00")

    assert user.authenticate("correct horse battery")
  end

  test "a short legacy password is still migrated to bcrypt on login" do
    user = create(:user, name: "Legacy", password: "correct horse battery")
    user.update_columns(password_digest: nil, salt: "s", hashed_password: User.legacy_hash("short", "s"))

    assert_equal user, User.authenticate("Legacy", "short")

    user.reload

    assert user.authenticate("short")
    assert_nil user.hashed_password
    assert_nil user.salt
  end

  # --- Schritt 3: Reset-Token (§3) ------------------------------------------

  test "a password reset token resolves back to its user" do
    user = create(:user)
    token = user.password_reset_token

    assert_equal user, User.find_by_password_reset_token!(token)
  end

  test "a reset token is single-use: setting a new password invalidates it" do
    user = create(:user)
    token = user.password_reset_token
    user.update!(password: "a brand new passphrase", password_confirmation: "a brand new passphrase")

    assert_raises(ActiveSupport::MessageVerifier::InvalidSignature) do
      User.find_by_password_reset_token!(token)
    end
  end

  test "a reset token is still valid shortly before 15 minutes" do
    user = create(:user)
    token = user.password_reset_token

    travel 14.minutes do
      assert_equal user, User.find_by_password_reset_token!(token)
    end
  end

  test "a reset token expires after 15 minutes" do
    user = create(:user)
    token = user.password_reset_token

    travel 16.minutes do
      assert_raises(ActiveSupport::MessageVerifier::InvalidSignature) do
        User.find_by_password_reset_token!(token)
      end
    end
  end

  test "a legacy user without a bcrypt digest gets a working, single-use reset token" do
    user = create(:user)
    user.update_columns(password_digest: nil, salt: "s", hashed_password: User.legacy_hash("old secret", "s"))
    token = user.password_reset_token

    assert_equal user, User.find_by_password_reset_token!(token)

    user.update!(password: "a brand new passphrase", password_confirmation: "a brand new passphrase")

    assert_raises(ActiveSupport::MessageVerifier::InvalidSignature) do
      User.find_by_password_reset_token!(token)
    end
  end

  # --- Schritt 5: Login-Wert auflösen (§3) ----------------------------------

  test "a login resolves to the user by name" do
    user = create(:user, name: "Anna Muster")

    assert_equal user, User.find_by_login("Anna Muster")
  end

  test "a login resolves to the user by email" do
    user = create(:user, email: "anna@example.com")

    assert_equal user, User.find_by_login("anna@example.com")
  end

  test "a login ignores surrounding whitespace" do
    user = create(:user, email: "anna@example.com")

    assert_equal user, User.find_by_login("  anna@example.com \n")
  end

  test "an unknown login resolves to nobody" do
    create(:user)

    assert_nil User.find_by_login("nobody@example.com")
  end

  test "a blank or missing login resolves to nobody" do
    create(:user)

    assert_nil User.find_by_login("")
    assert_nil User.find_by_login(nil)
  end

  # --- Schritt 8: Login-Brute-Force-Backoff (§4 d) --------------------------

  test "a single failed login costs only a fraction of a second" do
    assert_operator LoginThrottle.backoff(1), :<, 0.1.seconds
  end

  test "the backoff grows with every failure and stays under a second around ten" do
    assert_operator LoginThrottle.backoff(10), :<, 1.second
    assert_operator LoginThrottle.backoff(11), :>, LoginThrottle.backoff(10)
    assert_operator LoginThrottle.backoff(50), :>, 5.seconds
  end

  test "the backoff is capped at one minute" do
    assert_operator LoginThrottle.backoff(70), :<, 60.seconds
    assert_equal 60.seconds, LoginThrottle.backoff(80)
    assert_equal 60.seconds, LoginThrottle.backoff(10_000)
  end

  # --- Schritt 9: Schwaches-Passwort-Prädikat (§4 e) ------------------------

  test "passwords of 7 or fewer characters are weak whatever their classes" do
    assert PasswordStrength.weak?("Ab3$x!7")
    assert PasswordStrength.weak?("aaaaaaa")
  end

  test "an 8 to 11 character password with at most two character classes is weak" do
    assert PasswordStrength.weak?("abcdefgh")
    assert PasswordStrength.weak?("abcdefg1")
    assert PasswordStrength.weak?("abcdefghij1")
  end

  test "an 8 to 11 character password with three character classes is not weak" do
    assert_not PasswordStrength.weak?("Abcdefg1")
    assert_not PasswordStrength.weak?("abcdefg1!")
    assert_not PasswordStrength.weak?("abc def 1")
  end

  test "passwords of 12 or more characters are never weak" do
    assert_not PasswordStrength.weak?("abcdefghijkl")
    assert_not PasswordStrength.weak?("aaaaaaaaaaaaaaaa")
  end

  test "umlauts count as letters, not as special characters" do
    assert PasswordStrength.weak?("äbcdefg1")
    assert_not PasswordStrength.weak?("Äbcdefg1")
  end

  test "length is counted in characters, not bytes" do
    assert PasswordStrength.weak?("äöüäöüä1")
  end
end

# class LoginUserModelSpecTest < ActiveSupport::TestCase
#   # --- Schritt 11: Credential / passkey_eligible? (§6) ----------------------
#
#   test "every personal role may register passkeys, the shared account may not" do
#     assert create(:user, role: :owner).passkey_eligible?
#     assert create(:user, role: :member).passkey_eligible?
#     assert_not create(:user, role: :shared_account).passkey_eligible?
#   end
#
#   test "a credential belongs to its user and needs a unique external_id" do
#     user = create(:user)
#     create(:credential, user: user, external_id: "abc")
#     dup = build(:credential, user: user, external_id: "abc")
#
#     assert_not dup.valid?
#   end
#
#   # --- Schritt 18: Externen-Aktivität (§9) ----------------------------------
#   # login_allowed? ist wahr bei Reservation finish > vor 1 Monat ODER letztem
#   # Login < 6 Mt ODER Reaktivierung < 6 Mt; sonst gesperrt.
#
#   test "a fresh login keeps an external active" do
#     external = create(:external, last_login_at: 2.months.ago)
#
#     assert external.login_allowed?
#   end
#
#   test "an upcoming reservation keeps an external active even without recent login" do
#     external = create(:external, last_login_at: 2.years.ago, reactivated_at: 2.years.ago)
#     create(:reservation, user: external, start: 1.week.from_now, finish: 1.week.from_now + 2.days)
#
#     assert external.login_allowed?
#   end
#
#   test "an external idle for over six months with no recent reservation is blocked" do
#     external = create(:external, last_login_at: 7.months.ago, reactivated_at: 7.months.ago)
#
#     assert_not external.login_allowed?
#   end
#
#   test "reactivation within six months re-enables login" do
#     external = create(:external, last_login_at: 2.years.ago, reactivated_at: 1.month.ago)
#
#     assert external.login_allowed?
#   end
#
#   test "non-external roles are always allowed regardless of activity" do
#     assert create(:user, role: :member, last_login_at: 5.years.ago).login_allowed?
#   end
#
#   # --- Schritt 21: ExternalInvitation + Invite-Token (§7) -------------------
#
#   test "inviting an external creates the user, assigns the owner and stamps activity" do
#     owner = create(:user, role: :owner)
#
#     external = nil
#     assert_difference -> { User.count }, 1 do
#       external = ExternalInvitation.create(owner: owner, name: "Familie Meier",
#                                            email: "meier@example.com", telefon: "079 111 22 33")
#     end
#     assert external.external?
#     assert_equal owner, external.responsible_user
#     assert external.reactivated_at.present?
#     assert_equal 1, ActionMailer::Base.deliveries.size
#   end
#
#   test "the invite token works before any real password is set and is single-use" do
#     owner = create(:user, role: :owner)
#     external = ExternalInvitation.create(owner: owner, name: "Sportverein",
#                                          email: "verein@example.com", telefon: "")
#     token = external.generate_token_for(:invite)
#
#     assert_equal external, User.find_by_invite_token!(token)
#
#     external.update!(password: "the guests own passphrase", password_confirmation: "the guests own passphrase")
#     assert_raises(ActiveSupport::MessageVerifier::InvalidSignature) do
#       User.find_by_invite_token!(token)
#     end
#   end
# end
