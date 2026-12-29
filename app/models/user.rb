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

class User < ApplicationRecord
  ROLE_LABELS = {
    "owner" => "Miteigentümer/in",
    "member" => "Nutzungsberechtigte/r",
    "external" => "Externe/r",
    "shared_account" => "Haus-Login"
  }.freeze

  # external is only assignable once externals can be created together with
  # their responsible owner; until then it is not offered as a selectable role.
  ASSIGNABLE_ROLE_LABELS = ROLE_LABELS.except("external").freeze

  WEAK_PASSWORD_NOTICE_INTERVAL = 1.year
  PASSKEY_NUDGE_INTERVAL = 60.days

  enum :role, ROLE_LABELS.keys.index_with(&:itself), default: "member"

  has_many :reservations, dependent: :restrict_with_error
  has_many :sessions, dependent: :destroy
  has_many :passkeys, dependent: :destroy
  has_many :log_entries, dependent: :nullify
  has_many :dependents, class_name: "User", foreign_key: :responsible_user_id,
                        inverse_of: :responsible_user, dependent: :restrict_with_error
  belongs_to :responsible_user, class_name: "User", optional: true

  # validations: false because the built-in digest-presence check rejects
  # legacy users (bcrypt not set yet, only a SHA1 hash). We validate the
  # password ourselves, treating a legacy hash as a present password.
  has_secure_password validations: false

  validates :name, uniqueness: true
  validates :email, uniqueness: true
  validates :name, :email, presence: true
  # The database collation treats the Unicode variants as equal to a plain @,
  # so such a name would still match another user's email at login.
  validates :name, format: { without: /[@＠﹫]/, message: :contains_at_sign }
  validates :email, format: { with: /\A.*@.*\z/, message: :lacks_at_sign }, allow_blank: true
  validates :password, confirmation: true, allow_blank: true
  validates :password, length: { minimum: 12 }, allow_blank: true
  validate :password_must_be_set
  # A reset that keeps the old password would turn the reset link into a
  # login link, so a reset has to provide a new password.
  validates :password, presence: true, on: :password_reset
  validates :responsible_user, presence: true, if: :external?
  validates :responsible_user, absence: true, unless: :external?
  validate :responsible_user_must_be_owner

  before_save :clear_legacy_password, if: -> { password_digest_changed? && password_digest.present? }

  def <=>(other)
    name <=> other.name
  end

  def role_label
    ROLE_LABELS.fetch(role)
  end

  def logbook_name
    shared_account? ? Reservation.ongoing&.visitor_name : name
  end

  def may_reserve?
    owner? || member?
  end

  def may_see_user_list?
    owner? || member?
  end

  def may_see_billing?
    owner? || member?
  end

  def may_edit_own_account?
    !shared_account?
  end

  def may_change_password?
    !shared_account?
  end

  def may_use_passkeys?
    !shared_account?
  end

  def ensure_webauthn_id
    # Users with otherwise invalid legacy data must still be able to register.
    update_columns(webauthn_id: WebAuthn.generate_user_id) if webauthn_id.blank? # rubocop:disable Rails/SkipsModelValidations
    webauthn_id
  end

  def self.find_by_login(login)
    login = login.to_s.strip
    return nil if login.empty?

    find_by(name: login) || find_by(email: login)
  end

  def self.authenticate(login, password)
    find_by_login(login)&.authenticate_including_legacy(password)
  end

  def authenticate_including_legacy(password)
    return self if authenticate(password)
    return rehash_legacy_password(password) if legacy_password?(password)

    nil
  end

  def legacy_password?(password)
    return false if salt.blank? || hashed_password.blank?

    ActiveSupport::SecurityUtils.secure_compare(self.class.legacy_hash(password, salt), hashed_password)
  end

  def rehash_legacy_password(password)
    self.password = password
    # Legacy passwords may be shorter than the current minimum length; they
    # must still migrate to bcrypt, so the digest is written without validation.
    update_columns(password_digest: password_digest, hashed_password: nil, salt: nil) # rubocop:disable Rails/SkipsModelValidations
    self
  end

  def weak_password_notice_due?(password)
    may_change_password? &&
      PasswordStrength.weak?(password) &&
      (last_weak_pw_notice_at.nil? || last_weak_pw_notice_at < WEAK_PASSWORD_NOTICE_INTERVAL.ago)
  end

  def record_weak_password_notice
    update_columns(last_weak_pw_notice_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def passkey_nudge_allowed?
    may_use_passkeys? && passkeys.none?
  end

  def passkey_nudge_due?
    passkey_nudge_allowed? && (last_passkey_nudge_at.nil? || last_passkey_nudge_at < PASSKEY_NUDGE_INTERVAL.ago)
  end

  def record_passkey_nudge
    update_columns(last_passkey_nudge_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end

  def self.legacy_hash(password, salt)
    Digest::SHA1.hexdigest("#{password}sdf#{salt}")
  end

  private

  def password_must_be_set
    return if password_digest.present? || hashed_password.present?

    errors.add(:password, :blank)
  end

  def responsible_user_must_be_owner
    return if responsible_user.blank?

    errors.add(:responsible_user, :invalid) unless responsible_user.owner?
  end

  def clear_legacy_password
    self.salt = nil
    self.hashed_password = nil
  end
end
