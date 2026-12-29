# frozen_string_literal: true

require "test_helper"

class ReservationsHelperTest < ActionView::TestCase
  test "reservation_type_label marks exclusive stays" do
    assert_equal "Aufenthalt, exklusiv", label_for(Reservation::AUFENTHALT, exclusive: true)
    assert_equal "Aufenthalt", label_for(Reservation::AUFENTHALT, exclusive: false)
  end

  test "reservation_type_label keeps the names of former stay types" do
    assert_equal "Kurzaufenthalt, exklusiv", label_for("Kurzaufenthalt", exclusive: true)
    assert_equal "Ferienaufenthalt", label_for("Ferienaufenthalt", exclusive: false)
  end

  test "reservation_type_label leaves out exclusivity where it is implied" do
    assert_equal "Grossanlass", label_for(Reservation::GROSSANLASS, exclusive: true)
    assert_equal "Nutzung durch Dritte", label_for(Reservation::EXTERNE_NUTZUNG, exclusive: true)
  end

  private

  def label_for(type, exclusive:)
    reservation_type_label(build(:reservation, type_of_reservation: type, is_exclusive: exclusive))
  end
end
