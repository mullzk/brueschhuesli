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
FactoryBot.define do
  factory :passkey do
    user
    sequence(:external_id) { |n| "credential-#{n}" }
    public_key { "a public key" }
    nickname { "iPhone" }
  end
end
