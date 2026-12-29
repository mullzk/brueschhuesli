# frozen_string_literal: true

# == Schema Information
#
# Table name: log_entries
#
#  id           :bigint           not null, primary key
#  author_name  :string(255)      not null
#  done_at      :datetime
#  done_by_name :string(255)
#  kind         :string(255)      not null
#  text         :string(500)      not null
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  user_id      :bigint
#
# Indexes
#
#  index_log_entries_on_created_at  (created_at)
#  index_log_entries_on_user_id     (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#
FactoryBot.define do
  factory :log_entry do
    kind { "action" }
    text { "Honig ist ausgegangen" }
    author_name { "Vera" }

    trait(:action) { kind { "action" } }
    trait(:info) { kind { "info" } }
    trait :done do
      kind { "action" }
      done_at { Time.current }
      done_by_name { "Roman" }
    end
  end
end
