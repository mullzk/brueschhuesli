# frozen_string_literal: true

require "test_helper"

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
class LogEntryTest < ActiveSupport::TestCase
  test "completing twice keeps the first name and time" do
    entry = create(:log_entry, :done, done_by_name: "Roman", done_at: Time.utc(2026, 7, 4, 10, 0))

    entry.complete(by: "Vera")

    assert_equal [ "Roman", Time.utc(2026, 7, 4, 10, 0) ], entry.reload.values_at(:done_by_name, :done_at)
  end

  test "entries written at the same moment are ordered by their creation" do
    freeze_time
    first = create(:log_entry)
    second = create(:log_entry)

    assert_equal [ second, first ], LogEntry.newest_first.to_a
  end
end
