# frozen_string_literal: true

require "test_helper"

class LoginUserModelSpecTest < ActiveSupport::TestCase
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

  test "only owners and members may see the user list" do
    assert_equal %w[owner member], roles_where(&:may_see_user_list?)
  end

  test "only owners and members may see the billing" do
    assert_equal %w[owner member], roles_where(&:may_see_billing?)
  end

  test "everyone except the house login may change their password" do
    assert_equal %w[owner member external], roles_where(&:may_change_password?)
  end

  test "a new user has no webauthn handle until a first passkey is registered" do
    assert_nil create(:user).webauthn_id
  end

  test "many users without a passkey can coexist without a webauthn handle" do
    create(:user)

    assert_nothing_raised { create(:user) }
  end

  test "two users cannot share the same webauthn handle" do
    create(:user, webauthn_id: "the same handle")

    assert_raises(ActiveRecord::RecordNotUnique) do
      create(:user, webauthn_id: "the same handle")
    end
  end

  test "everyone except the house login may use passkeys" do
    assert_equal %w[owner member external], roles_where(&:may_use_passkeys?)
  end

  test "a passkey needs an external id, a public key and a nickname" do
    passkey = build(:passkey, external_id: nil, public_key: nil, nickname: "")

    assert_not passkey.valid?
    assert_equal %i[external_id nickname public_key], passkey.errors.attribute_names.sort
  end

  test "an external id is unique across all users" do
    create(:passkey, external_id: "the same credential")
    passkey = build(:passkey, external_id: "the same credential")

    assert_not passkey.valid?
    assert_includes passkey.errors.attribute_names, :external_id
  end

  test "an external id longer than 255 characters is rejected" do
    assert_not build(:passkey, external_id: "a" * 256).valid?
    assert_predicate build(:passkey, external_id: "a" * 255), :valid?
  end

  test "the house login cannot hold a passkey" do
    passkey = build(:passkey, user: build(:user, role: "shared_account"))

    assert_not passkey.valid?
    assert_includes passkey.errors.attribute_names, :user
  end

  test "a new passkey starts with a sign count of zero and has never been used" do
    passkey = create(:passkey)

    assert_equal 0, passkey.sign_count
    assert_nil passkey.last_used_at
  end

  test "the sign count holds the full unsigned 32-bit range" do
    passkey = create(:passkey, sign_count: (2**32) - 1)

    assert_equal (2**32) - 1, passkey.reload.sign_count
  end

  test "a user can hold several passkeys, even with the same nickname" do
    user = create(:user)
    create(:passkey, user: user, nickname: "iPhone")
    create(:passkey, user: user, nickname: "iPhone")

    assert_equal 2, user.passkeys.count
  end

  test "deleting a user deletes their passkeys" do
    passkey = create(:passkey)

    passkey.user.destroy!

    assert_not Passkey.exists?(passkey.id)
  end

  test "the overview holds running and upcoming reservations and the past ones begun this year" do
    user = create(:user)
    [
      [ "2025-06-01 10:00", "2025-06-03 10:00" ],
      [ "2025-12-30 10:00", "2026-01-02 10:00" ],
      [ "2026-01-05 10:00", "2026-01-06 10:00" ],
      [ "2026-02-01 10:00", "2026-02-02 10:00" ],
      [ "2026-03-01 10:00", "2026-03-02 10:00" ],
      [ "2026-04-01 10:00", "2026-04-02 10:00" ],
      [ "2026-05-01 10:00", "2026-05-02 10:00" ],
      [ "2026-05-20 10:00", "2026-05-21 10:00" ],
      [ "2026-06-14 10:00", "2026-06-16 10:00" ],
      [ "2026-08-01 10:00", "2026-08-03 10:00" ],
      [ "2027-03-01 10:00", "2027-03-02 10:00" ]
    ].each { |start, finish| reserve(user, start, finish) }

    travel_to at("2026-06-15 12:00") do
      assert_equal %w[2026-01-05 2026-02-01 2026-03-01 2026-04-01 2026-05-01 2026-05-20 2026-06-14 2026-08-01 2027-03-01],
                   overview_start_days(user)
    end
  end

  test "the overview reaches back to the last five past reservations across the year boundary" do
    user = create(:user)
    %w[2025-07-01 2025-08-01 2025-09-01 2025-10-01 2025-11-01 2025-12-01 2026-01-10].each do |day|
      reserve(user, "#{day} 10:00", "#{day} 18:00")
    end

    travel_to at("2026-02-10 12:00") do
      assert_equal %w[2025-09-01 2025-10-01 2025-11-01 2025-12-01 2026-01-10], overview_start_days(user)
    end
  end

  test "the overview holds only the user's own reservations" do
    user = create(:user)
    reserve(user, "2026-06-20 10:00", "2026-06-21 10:00")
    reserve(create(:user), "2026-06-22 10:00", "2026-06-23 10:00")
    reserve(create(:user), "2026-06-01 10:00", "2026-06-02 10:00")

    travel_to at("2026-06-15 12:00") do
      assert_equal %w[2026-06-20], overview_start_days(user)
    end
  end

  private

  def reserve(user, start, finish)
    create(:reservation, user: user, start: at(start), finish: at(finish))
  end

  def overview_start_days(user)
    Reservation.overview_for(user).map { |reservation| reservation.start.to_date.iso8601 }.sort
  end

  def roles_where(&)
    User.roles.keys.select { |role| build(:user, role: role).then(&) }
  end
end
