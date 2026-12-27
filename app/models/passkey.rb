# frozen_string_literal: true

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
class Passkey < ApplicationRecord
  belongs_to :user

  validates :external_id, presence: true, uniqueness: true, length: { maximum: 255 }
  validates :public_key, presence: true
  validates :nickname, presence: true, length: { maximum: 255 }
  validate :user_must_be_allowed_to_use_passkeys

  def record_use(sign_count:)
    update!(sign_count: sign_count, last_used_at: Time.current)
  end

  private

  def user_must_be_allowed_to_use_passkeys
    return if user.blank?

    errors.add(:user, :invalid) unless user.may_use_passkeys?
  end
end
