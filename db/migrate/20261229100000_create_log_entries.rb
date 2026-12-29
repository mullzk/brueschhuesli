# frozen_string_literal: true

class CreateLogEntries < ActiveRecord::Migration[8.1]
  def change
    create_table :log_entries do |t|
      t.references :user, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false
      t.string :text, null: false, limit: 500
      t.string :author_name, null: false
      t.datetime :done_at
      t.string :done_by_name

      t.timestamps
    end
    add_index :log_entries, :created_at
  end
end
