# frozen_string_literal: true

require "test_helper"

class SwissClockTest < ActiveSupport::TestCase
  test "the Swiss clock is one hour ahead of UTC in winter and two in summer" do
    travel_to Time.utc(2026, 1, 10, 10, 0)

    assert_equal Time.utc(2026, 1, 10, 11, 0), SwissClock.now_as_stored_in_reservations

    travel_to Time.utc(2026, 7, 10, 10, 0)

    assert_equal Time.utc(2026, 7, 10, 12, 0), SwissClock.now_as_stored_in_reservations
  end

  test "today changes at Swiss midnight in winter" do
    travel_to Time.utc(2026, 12, 29, 22, 59)

    assert_equal Date.new(2026, 12, 29), SwissClock.today

    travel_to Time.utc(2026, 12, 29, 23, 0)

    assert_equal Date.new(2026, 12, 30), SwissClock.today
  end

  test "today changes at Swiss midnight in summer" do
    travel_to Time.utc(2026, 7, 9, 21, 59)

    assert_equal Date.new(2026, 7, 9), SwissClock.today

    travel_to Time.utc(2026, 7, 9, 22, 0)

    assert_equal Date.new(2026, 7, 10), SwissClock.today
  end
end
