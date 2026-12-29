# frozen_string_literal: true

require "application_system_test_case"

class AbrechnungTest < ApplicationSystemTestCase
  test "the year-end accounting lists a user's fee" do
    user = sign_in_as
    create(:reservation, user: user) # 2019-02-01, 4h short stay -> 15 CHF

    visit abrechnung_jahresstatistik_path(year: 2019)

    assert_link "Resident"
    assert_text "15.-"
  end

  test "the per-user billing detail renders the fee in HTML" do
    user = sign_in_as
    create(:reservation, user: user) # 2019-02-01, 4h short stay -> 15 CHF

    visit abrechnung_benutzer_path(id: user.id, year: 2019)

    assert_text Reservation::AUFENTHALT
    assert_text "15.-"
  end

  test "the per-user billing detail stacks period, duration with type and fee, and comment on mobile" do
    resize_to(:mobile)
    user = sign_in_as
    create_long_reservation(user)

    visit abrechnung_benutzer_path(id: user.id, year: 2026)

    assert_selector ".stacked-table tbody tr", count: 1
    period, duration, type, fee, comment = stacked_cell_boxes

    assert_operator period["bottom"], :<=, duration["top"]
    assert_side_by_side duration, type, fee
    assert_operator fee["bottom"], :<=, comment["top"]
    assert_no_horizontal_scrolling
  end

  test "the detailed billing list stacks name, period, and duration with type and fee on mobile" do
    resize_to(:mobile)
    create_long_reservation(sign_in_as)

    visit abrechnung_detailliste_path(year: 2026)

    assert_selector ".stacked-table tbody tr", count: 1
    name, period, duration, type, fee = stacked_cell_boxes

    assert_operator name["bottom"], :<=, period["top"]
    assert_operator period["bottom"], :<=, duration["top"]
    assert_side_by_side duration, type, fee
    assert_no_horizontal_scrolling
  end

  test "the year-end accounting fits on mobile" do
    resize_to(:mobile)
    create_long_reservation(sign_in_as)

    visit abrechnung_jahresstatistik_path(year: 2026)

    assert_link "Resident"
    assert_no_horizontal_scrolling
  end

  private

  def create_long_reservation(user)
    create(:reservation, user: user, start: at("2026-07-01 12:00"), finish: at("2026-07-03 20:20"),
                         is_exclusive: true, comment: "Ein längerer Kommentar zur Reservation " * 3)
  end

  def assert_side_by_side(*boxes)
    boxes.each_cons(2) do |left, right|
      assert_operator left["right"], :<=, right["left"]
      assert_operator right["top"], :<, left["bottom"]
    end
  end
end
