# frozen_string_literal: true

module SwissClock
  ZONE = "Europe/Zurich"

  # Reservations store the Swiss wall clock as if it were UTC, so comparing
  # them with the real time would be off by one or two hours.
  def self.now_as_stored_in_reservations
    Time.current.in_time_zone(ZONE).time
  end

  def self.today
    now_as_stored_in_reservations.to_date
  end
end
