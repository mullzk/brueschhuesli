# frozen_string_literal: true

# == Schema Information
#
# Table name: reservations
#
#  id                  :bigint           not null, primary key
#  comment             :text(65535)
#  finish              :datetime         not null
#  is_exclusive        :boolean
#  start               :datetime         not null
#  type_of_reservation :string(255)      not null
#  created_at          :datetime         not null
#  updated_at          :datetime         not null
#  user_id             :bigint
#
# Indexes
#
#  index_reservations_on_user_id  (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (user_id => users.id)
#

class Reservation < ApplicationRecord
  extend Forwardable
  include ReservationOverview

  AUFENTHALT = "Aufenthalt"
  GROSSANLASS = "Grossanlass"
  EXTERNE_NUTZUNG = "Nutzung durch Dritte"
  TYPES = [ AUFENTHALT, GROSSANLASS, EXTERNE_NUTZUNG ].freeze

  belongs_to :user
  validates :start, :finish, :type_of_reservation, presence: true
  validates :type_of_reservation, inclusion: { in: TYPES }, allow_blank: true
  validate :external_use_must_be_reserved_for_owner
  validate :timeslot_must_not_overlap, :finish_must_be_after_start, :duration_must_not_exceed_a_week,
           if: :period_given?

  def self.types_offered_to(user)
    user.owner? ? TYPES : TYPES - [ EXTERNE_NUTZUNG ]
  end

  def_delegators :period, :duration, :duration_in_8_hour_blocks, :nights

  def period
    ReservationPeriod.new(start: start, finish: finish)
  end

  def billed_fee
    billing.fee
  end

  def external_use?
    type_of_reservation == EXTERNE_NUTZUNG
  end

  def visitor_name
    external_use? ? "Extern (#{user.name})" : user.name
  end

  def editable_by?(user)
    user.owner? || user_id == user.id
  end

  def billing
    ReservationBilling.new(
      external: external_use?,
      owner: user.owner?,
      blocks: duration_in_8_hour_blocks,
      nights: nights
    )
  end
  private :billing

  scope :beginning_in, ->(range) { where(start: range) }
  scope :overlapping, ->(range) { where("start < ? AND finish > ?", range.end, range.begin).order(:start) }
  scope :for_user, ->(user) { where(user: user) }

  def self.ongoing
    now = SwissClock.now_as_stored_in_reservations
    where("start <= ? AND finish > ?", now, now).order(:start).first
  end

  def self.next_visit
    where("start > ?", SwissClock.now_as_stored_in_reservations).order(:start).first
  end

  # Builds a range from two endpoints given in any order. A Date upper bound covers
  # its whole day by extending to the next midnight, which is excluded because it
  # already belongs to the following day; a DateTime is already a precise instant.
  # Active Record casts the bounds to the column type.
  def self.day_aware_range(time_a, time_b)
    lower, upper = [ time_a, time_b ].minmax
    upper += 1.day unless upper.respond_to?(:hour)
    lower...upper
  end
  private_class_method :day_aware_range

  # Reservations beginning in a timeslot: one spanning multiple months is reported
  # only in its first month. This keeps the tariff calculation much simpler.
  def self.find_reservations_beginning_in_timeslot(time_a, time_b)
    beginning_in(day_aware_range(time_a, time_b))
  end

  def self.find_reservations_beginning_in_month(month)
    find_reservations_beginning_in_timeslot(month.beginning_of_month, month.end_of_month)
  end

  def self.find_reservations_beginning_in_year(year)
    find_reservations_beginning_in_timeslot(year.beginning_of_year, year.end_of_year)
  end

  def self.reservations_for_user_in_timeslot(user, time_a, time_b)
    find_reservations_beginning_in_timeslot(time_a, time_b).for_user(user)
  end

  def self.reservations_for_user_in_month(user, month)
    find_reservations_beginning_in_month(month).for_user(user)
  end

  def self.reservations_for_user_in_year(user, year)
    find_reservations_beginning_in_year(year).for_user(user)
  end

  def self.find_reservations_on_date(date)
    find_reservations_in_timeslot(date, date).sort { |a, b| a.begin_on_day(date) <=> b.begin_on_day(date) }
  end

  def self.find_reservations_in_timeslot(time_a, time_b)
    overlapping(day_aware_range(time_a, time_b))
  end

  def begin_on_day(day)
    day_projection(day).begins_at
  end

  def end_on_day(day)
    day_projection(day).ends_at
  end

  def fills_complete_day?(day)
    day_projection(day).complete?
  end

  def on_day?(day)
    day_projection(day).overlaps?
  end

  def hours_on_day(day)
    day_projection(day).hours
  end

  def day_projection(day)
    ReservationDay.new(start: start, finish: finish, day: day)
  end
  private :day_projection

  protected

  def <=>(other)
    start <=> other.start
  end

  def period_given?
    start.present? && finish.present?
  end

  def external_use_must_be_reserved_for_owner
    return if user.nil? || user.owner?

    errors.add(:type_of_reservation, :requires_owner) if external_use?
  end

  def timeslot_must_not_overlap
    conflicts = Reservation.find_reservations_in_timeslot(start, finish).to_a
    conflicts.delete(self) # Needed for validation on Updates, otherwise we conflict with our old version
    conflicts.each do |conflict|
      errors.add(:base, "Überlappt mit der Reservation von #{conflict.user.name} (#{conflict.period})")
    end
  end

  def finish_must_be_after_start
    errors.add(:finish, "muss zeitlich hinter dem Reservations-Beginn sein") if finish <= start
  end

  def duration_must_not_exceed_a_week
    return unless duration > 7.days

    errors.add(:finish, "Anfang und Ende liegen zu weit auseinander. " \
                        "Das Brüschhüsli kann für maximal 7 Tage reserviert werden")
  end
end
