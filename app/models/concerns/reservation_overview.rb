# frozen_string_literal: true

module ReservationOverview
  extend ActiveSupport::Concern

  MINIMUM_PAST_RESERVATIONS = 5

  included do
    scope :past, -> { where(finish: ..SwissClock.now_as_stored_in_reservations) }
    scope :running_or_upcoming, -> { where.not(finish: ..SwissClock.now_as_stored_in_reservations) }
  end

  class_methods do
    def overview_for(user)
      own = for_user(user)
      latest_past_ids = own.past.order(start: :desc).limit(MINIMUM_PAST_RESERVATIONS).ids

      own.running_or_upcoming
         .or(own.where(id: latest_past_ids))
         .or(reservations_for_user_in_year(user, SwissClock.today))
    end
  end

  def past?
    finish <= SwissClock.now_as_stored_in_reservations
  end
end
