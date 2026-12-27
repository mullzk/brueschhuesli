# frozen_string_literal: true

# == Schema Information
#
# Table name: users
#
#  id                     :bigint           not null, primary key
#  email                  :string(255)
#  has_to_change_password :boolean
#  hashed_password        :string(255)
#  last_passkey_nudge_at  :datetime
#  last_weak_pw_notice_at :datetime
#  name                   :string(255)
#  password_digest        :string(255)
#  role                   :string(255)      default("member"), not null
#  salt                   :string(255)
#  telefon                :string(255)
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#  responsible_user_id    :bigint
#  webauthn_id            :string(255)
#
# Indexes
#
#  index_users_on_email                (email) UNIQUE
#  index_users_on_name                 (name) UNIQUE
#  index_users_on_responsible_user_id  (responsible_user_id)
#  index_users_on_webauthn_id          (webauthn_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (responsible_user_id => users.id)
#

require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "Unknown User is not found" do
    dbuser = User.find_by(name: "rumpelstilzchen")

    assert_not dbuser
  end

  test "validation messages are German" do
    user = User.new(password: "geheim", password_confirmation: "anders")
    user.valid?

    assert_includes user.errors.full_messages, "Name muss ausgefüllt werden"
    assert_includes user.errors.full_messages, "Passwort-Bestätigung stimmt nicht mit Passwort überein"
  end

  test "a saved user stores its password hashed, not in clear text" do
    user = FactoryBot.build(:user, name: "Stefan", email: "test@mail.com")
    user.password = "correct horse battery"
    user.save
    dbuser = User.find_by(name: "Stefan")

    assert dbuser
    assert_not dbuser.password == "correct horse battery"
  end

  test "authentication with the correct password passes" do
    user = FactoryBot.build(:user, name: "Stefan", email: "test@mail.com")
    user.password = "correct horse battery"
    user.save

    assert User.authenticate("Stefan", "correct horse battery")
  end

  test "authentication with a wrong password is rejected" do
    user = FactoryBot.build(:user, name: "Stefan", email: "test@mail.com")
    user.password = "correct horse battery"
    user.save

    assert_not User.authenticate("Stefan", "test")
  end

  test "authentication with no password is rejected" do
    user = FactoryBot.build(:user, name: "Stefan", email: "test@mail.com")
    user.password = "correct horse battery"
    user.save

    assert_not User.authenticate("Stefan", "")
  end

  test "authenticate works by name or by email" do
    create(:user, name: "Dora", email: "dora@example.com", password: "correct horse battery")

    assert User.authenticate("Dora", "correct horse battery")
    assert User.authenticate("dora@example.com", "correct horse battery")
    assert_not User.authenticate("Dora", "wrong")
  end

  test "legacy SHA1 user is transparently rehashed to bcrypt on login" do
    user = make_legacy_user("oldsecret")

    assert User.authenticate("Legacy", "oldsecret")
    user.reload

    assert_predicate user.password_digest, :present?
    assert_nil user.salt
    assert_nil user.hashed_password
    assert User.authenticate("Legacy", "oldsecret")
    assert_not User.authenticate("Legacy", "wrong")
  end

  test "legacy user with wrong password is rejected and left untouched" do
    user = make_legacy_user("oldsecret")

    assert_not User.authenticate("Legacy", "wrong")
    user.reload

    assert_nil user.password_digest
    assert_equal "legacy-salt", user.salt
    assert_equal User.legacy_hash("oldsecret", "legacy-salt"), user.hashed_password
  end

  # --- validations -----------------------------------------------------------

  test "name must be unique" do
    create(:user, name: "Hans")
    duplicate = build(:user, name: "Hans")

    assert_not duplicate.valid?
    assert_predicate duplicate.errors[:name], :present?
  end

  test "email must be unique" do
    create(:user, email: "shared@example.com")
    duplicate = build(:user, email: "shared@example.com")

    assert_not duplicate.valid?
    assert_predicate duplicate.errors[:email], :present?
  end

  test "a name must not contain an @" do
    [ "dora@example.com", "@dora", "dora@", "dora＠example.com", "dora﹫example.com" ].each do |name|
      user = build(:user, name: name)

      assert_not user.valid?, name
      assert_equal [ "Name darf kein @ enthalten" ], user.errors.full_messages
    end
  end

  test "an email must contain an @" do
    user = build(:user, email: "dora.example.com")

    assert_not user.valid?
    assert_equal [ "eMail muss ein @ enthalten" ], user.errors.full_messages
  end

  test "a missing email is only reported as missing" do
    user = build(:user, email: "")

    assert_not user.valid?
    assert_equal [ "eMail muss ausgefüllt werden" ], user.errors.full_messages
  end

  test "nobody can take over another user's email login by using it as a name" do
    dora = create(:user, email: "dora@example.com")
    other = create(:user)

    assert_not other.update(name: "dora@example.com")
    assert_equal dora, User.find_by_login("dora@example.com")
  end

  test "name, email and password are required" do
    user = User.new

    assert_not user.valid?
    assert_predicate user.errors[:name], :present?
    assert_predicate user.errors[:email], :present?
    assert_predicate user.errors[:password], :present?
  end

  # --- password --------------------------------------------------------------

  test "blank password leaves no digest and is invalid" do
    user = User.new(name: "Blank", email: "blank@example.com")
    user.password = ""

    assert_nil user.password_digest
    assert_not user.valid?
    assert_predicate user.errors[:password], :present?
  end

  test "nil password leaves no digest" do
    user = User.new(name: "Nil", email: "nil@example.com")
    user.password = nil

    assert_nil user.password_digest
  end

  test "non-blank password populates the digest" do
    user = User.new(name: "Set", email: "set@example.com")
    user.password = "correct horse battery"

    assert_predicate user.password_digest, :present?
  end

  test "password confirmation must match when present" do
    user = build(:user)
    user.password = "correct horse battery"
    user.password_confirmation = "a different passphrase"

    assert_not user.valid?
    assert_predicate user.errors[:password_confirmation], :present?

    user.password_confirmation = "correct horse battery"

    assert_predicate user, :valid?
  end

  test "a new password needs at least 12 characters" do
    user = build(:user, password: "a" * 11)

    assert_not user.valid?
    assert_predicate user.errors[:password], :present?

    user.password = "a" * 12

    assert_predicate user, :valid?
  end

  test "a legacy user without a bcrypt digest stays valid and editable" do
    user = make_legacy_user("oldsecret")

    assert_predicate user, :valid?
    user.email = "moved@example.com"

    assert_predicate user, :valid?
  end

  test "setting a new password clears the legacy hash" do
    user = make_legacy_user("oldsecret")
    user.update!(password: "the new passphrase")

    assert_nil user.salt
    assert_nil user.hashed_password
    assert_predicate user.password_digest, :present?
  end

  test "a user with reservations cannot be destroyed" do
    user = create(:user)
    create(:reservation, user: user)

    assert_not user.destroy
    assert User.exists?(user.id)
  end

  # --- role model ------------------------------------------------------------

  test "a new user defaults to the member role" do
    assert_predicate build(:user), :member?
  end

  test "role predicates reflect the assigned role" do
    assert_predicate build(:user, role: :owner), :owner?
    assert_not build(:user, role: :owner).member?
  end

  test "role_label returns the German label" do
    assert_equal "Miteigentümer/in", build(:user, role: :owner).role_label
    assert_equal "Haus-Login", build(:user, role: :shared_account).role_label
  end

  test "may_reserve? is true only for owners and members" do
    assert_predicate build(:user, role: :owner), :may_reserve?
    assert_predicate build(:user, role: :member), :may_reserve?
    assert_not build(:user, role: :shared_account).may_reserve?
    assert_not build(:user, role: :external).may_reserve?
  end

  test "ROLE_LABELS covers every enum role" do
    assert_equal User.roles.keys.sort, User::ROLE_LABELS.keys.map(&:to_s).sort
  end

  test "external is not assignable until the responsible_user flow exists" do
    assert_not_includes User::ASSIGNABLE_ROLE_LABELS.keys, "external"
    assert_includes User::ROLE_LABELS.keys, "external"
  end

  test "an external user requires a responsible owner" do
    external = build(:user, role: :external, responsible_user: nil)

    assert_not external.valid?
    assert_predicate external.errors[:responsible_user], :present?
  end

  test "the responsible user must itself be an owner" do
    member = create(:user, role: :member)
    external = build(:user, role: :external, responsible_user: member)

    assert_not external.valid?
  end

  test "an external user with a responsible owner is valid" do
    owner = create(:user, role: :owner)
    external = build(:user, role: :external, responsible_user: owner)

    assert_predicate external, :valid?
  end

  test "non-external roles must not have a responsible user" do
    owner = create(:user, role: :owner)
    member = build(:user, role: :member, responsible_user: owner)

    assert_not member.valid?
    assert_predicate member.errors[:responsible_user], :present?
  end

  private

  def make_legacy_user(password, salt: "legacy-salt")
    user = User.create!(name: "Legacy", email: "legacy@example.com", password: "a temporary passphrase")
    user.update_columns(password_digest: nil, salt: salt,
                        hashed_password: User.legacy_hash(password, salt))
    user
  end
end
