# frozen_string_literal: true

require "test_helper"

# == Schema Information
#
# Table name: passkeys
#
#  id           :bigint           not null, primary key
#  last_used_at :datetime
#  nickname     :string(255)      not null
#  public_key   :text(65535)      not null
#  sign_count   :bigint           default(0), not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  external_id  :string(255)      not null
#  user_id      :bigint           not null
#
# Indexes
#
#  index_passkeys_on_external_id  (external_id) UNIQUE
#  index_passkeys_on_user_id      (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#
class PasskeyTest < ActiveSupport::TestCase
  test "external ids differing only in case are distinct credentials" do
    lowercase = create(:passkey, external_id: "abc")
    uppercase = create(:passkey, external_id: "ABC")

    assert_equal lowercase, Passkey.find_by(external_id: "abc")
    assert_equal uppercase, Passkey.find_by(external_id: "ABC")
  end

  test "the database rejects a duplicate external id that bypasses the validation" do
    create(:passkey, external_id: "the same credential")
    duplicate = build(:passkey, external_id: "the same credential")

    assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save!(validate: false) }
  end

  test "a passkey without a user is invalid" do
    passkey = build(:passkey, user: nil)

    assert_not passkey.valid?
    assert_equal %i[user], passkey.errors.attribute_names
  end

  test "an overlong external id is reported in German" do
    passkey = build(:passkey, external_id: "a" * 256)
    passkey.valid?

    assert_equal [ "ist zu lang (mehr als 255 Zeichen)" ], passkey.errors[:external_id]
  end

  test "a user kept because of reservations also keeps their passkeys" do
    passkey = create(:passkey)
    create(:reservation, user: passkey.user)

    assert_not passkey.user.destroy
    assert Passkey.exists?(passkey.id)
  end
end
