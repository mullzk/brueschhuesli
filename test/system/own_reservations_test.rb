# frozen_string_literal: true

require "application_system_test_case"

class OwnReservationsTest < ApplicationSystemTestCase
  test "each reservation stacks period, duration with type, and comment on mobile" do
    resize_to(:mobile)
    user = sign_in_as
    create(:reservation, user: user, start: at("2026-07-01 12:00"), finish: at("2026-07-03 20:20"),
                         is_exclusive: true, comment: "Ein längerer Kommentar zur Reservation " * 3)

    visit account_reservations_path

    assert_selector ".stacked-table tbody tr", count: 1
    period, duration, type, comment = stacked_cell_boxes

    assert_operator period["bottom"], :<=, duration["top"]
    assert_operator duration["right"], :<=, type["left"]
    assert_operator type["top"], :<, duration["bottom"]
    assert_operator type["bottom"], :<=, comment["top"]
    assert_no_horizontal_scrolling
  end

  test "a reservation without comment leaves no empty line on mobile" do
    resize_to(:mobile)
    create(:reservation, user: sign_in_as, start: at("2026-07-01 12:00"), finish: at("2026-07-01 20:00"), comment: "")

    visit account_reservations_path

    assert_selector ".stacked-table tbody tr", count: 1
    assert_no_selector ".stacked-table__note"
  end
end
