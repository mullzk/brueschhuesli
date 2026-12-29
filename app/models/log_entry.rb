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
class LogEntry < ApplicationRecord
  KIND_LABELS = { "action" => "Todo", "info" => "Info" }.freeze
  MAX_TEXT_LENGTH = 500
  CURRENT_INFO_COUNT = 5
  CURRENT_INFO_AGE = 180.days

  enum :kind, KIND_LABELS.keys.index_with(&:itself), default: "info", validate: true

  belongs_to :user, optional: true

  validates :text, presence: true, length: { maximum: MAX_TEXT_LENGTH }
  validates :author_name, presence: true, length: { maximum: 255 }

  before_save :clear_completion, if: :info?

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }
  scope :open_actions, -> { action.where(done_at: nil) }
  scope :current_infos, lambda {
    info.where(created_at: CURRENT_INFO_AGE.ago..).newest_first.limit(CURRENT_INFO_COUNT)
  }

  # MySQL supports no LIMIT inside an IN subquery, hence the separate query.
  def self.current
    open_actions.or(where(id: current_infos.pluck(:id))).newest_first
  end

  def kind_label
    KIND_LABELS.fetch(kind)
  end

  def done?
    done_at.present?
  end

  def complete(by:)
    update!(done_at: Time.current, done_by_name: by) if action? && !done?
  end

  def reopen
    update!(done_at: nil, done_by_name: nil)
  end

  private

  def clear_completion
    self.done_at = nil
    self.done_by_name = nil
  end
end
