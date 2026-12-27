# frozen_string_literal: true

require "test_helper"

class ReservationsHelperTest < ActionView::TestCase
  test "reservation_type_label marks exclusive short and long stays" do
    assert_equal "Kurzaufenthalt, exklusiv", label_for(Reservation::KURZAUFENTHALT, exclusive: true)
    assert_equal "Kurzaufenthalt", label_for(Reservation::KURZAUFENTHALT, exclusive: false)
    assert_equal "Ferienaufenthalt, exklusiv", label_for(Reservation::FERIENAUFENTHALT, exclusive: true, finish: "2026-06-05 10:00")
  end

  test "reservation_type_label leaves out exclusivity where it is implied" do
    assert_equal "Grossanlass", label_for(Reservation::GROSSANLASS, exclusive: true)
    assert_equal "Nutzung durch Dritte", label_for(Reservation::EXTERNE_NUTZUNG, exclusive: true)
  end

  test "reservation_type_label shows the type matching the duration" do
    assert_equal "Ferienaufenthalt", label_for(Reservation::KURZAUFENTHALT, exclusive: false, finish: "2026-06-05 10:00")
  end

  private

  def label_for(type, exclusive:, finish: "2026-06-02 10:00")
    reservation_type_label(build(:reservation, start: at("2026-06-01 10:00"), finish: at(finish),
                                               type_of_reservation: type, is_exclusive: exclusive))
  end
end
