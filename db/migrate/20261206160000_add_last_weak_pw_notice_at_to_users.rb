# frozen_string_literal: true

class AddLastWeakPwNoticeAtToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :last_weak_pw_notice_at, :datetime
  end
end
