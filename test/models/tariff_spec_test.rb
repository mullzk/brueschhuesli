# frozen_string_literal: true

require "test_helper"

class TariffModelSpecTest < ActiveSupport::TestCase
  test "a reservation starting at midnight on new year is reported in the new year only" do
    reservation = create(:reservation, start: at("2026-01-01 00:00"), finish: at("2026-01-01 10:00"))

    assert_includes Reservation.find_reservations_beginning_in_year(on("2026-01-01")), reservation
    assert_not_includes Reservation.find_reservations_beginning_in_year(on("2025-01-01")), reservation
  end

  test "a reservation starting at midnight on the first is reported in the new month only" do
    reservation = create(:reservation, start: at("2026-05-01 00:00"), finish: at("2026-05-01 10:00"))

    assert_includes Reservation.find_reservations_beginning_in_month(on("2026-05-01")), reservation
    assert_not_includes Reservation.find_reservations_beginning_in_month(on("2026-04-01")), reservation
  end

  test "members pay 15 francs for every started block of eight hours" do
    assert_equal 15, member_fee("2026-07-05 12:00", "2026-07-05 17:00")
    assert_equal 90, member_fee("2026-09-04 17:00", "2026-09-06 12:00")
    assert_equal 15, member_fee("2026-07-05 12:00", "2026-07-05 20:00")
    assert_equal 30, member_fee("2026-07-05 12:00", "2026-07-05 20:30")
  end

  test "members pay the same for exclusive and open stays" do
    assert_equal 90, member_fee("2026-09-04 17:00", "2026-09-06 12:00", is_exclusive: true)
    assert_equal 90, member_fee("2026-09-04 17:00", "2026-09-06 12:00", is_exclusive: false)
  end

  test "members pay the block rate for a big event" do
    assert_equal 45, member_fee("2026-08-15 10:00", "2026-08-16 08:00", type_of_reservation: Reservation::GROSSANLASS)
  end

  test "owners stay for free, exclusive or open" do
    assert_equal 0, owner_fee("2026-07-04 12:00", "2026-07-10 12:00", is_exclusive: true)
    assert_equal 0, owner_fee("2026-07-04 12:00", "2026-07-10 12:00", is_exclusive: false)
  end

  test "owners hold big events for free" do
    assert_equal 0, owner_fee("2026-08-15 10:00", "2026-08-16 08:00", type_of_reservation: Reservation::GROSSANLASS)
  end

  test "external use costs its owner 75 francs per night" do
    assert_equal 75, external_fee("2026-07-03 14:00", "2026-07-04 11:00")
    assert_equal 150, external_fee("2026-07-03 14:00", "2026-07-05 11:00")
  end

  test "external use without an overnight stay costs one night" do
    assert_equal 75, external_fee("2026-07-04 10:00", "2026-07-04 18:00")
  end

  test "external use ending at midnight does not add another night" do
    assert_equal 75, external_fee("2026-07-03 14:00", "2026-07-05 00:00")
  end

  test "a stay keeps its type regardless of its duration" do
    short = build(:reservation, start: at("2026-07-04 12:00"), finish: at("2026-07-04 18:00"), type_of_reservation: "Aufenthalt")
    long = build(:reservation, start: at("2026-07-04 12:00"), finish: at("2026-07-10 12:00"), type_of_reservation: "Aufenthalt")

    assert_predicate short, :valid?
    assert_predicate long, :valid?
    assert_equal %w[Aufenthalt Aufenthalt], [ short, long ].map(&:type_of_reservation)
  end

  test "the former stay types can no longer be saved" do
    %w[Kurzaufenthalt Ferienaufenthalt].each do |former_type|
      reservation = build(:reservation, type_of_reservation: former_type)

      assert_not reservation.valid?
      assert reservation.errors.of_kind?(:type_of_reservation, :inclusion)
    end
  end

  test "stored reservations of the former stay types are billed like any stay" do
    %w[Kurzaufenthalt Ferienaufenthalt].each do |former_type|
      assert_equal 90, member_fee("2026-09-04 17:00", "2026-09-06 12:00", type_of_reservation: former_type)
      assert_equal 0, owner_fee("2026-09-04 17:00", "2026-09-06 12:00", type_of_reservation: former_type)
    end
  end

  test "external use can only be reserved for an owner" do
    for_owner = build(:reservation, user: create(:user, role: :owner), type_of_reservation: Reservation::EXTERNE_NUTZUNG)
    for_member = build(:reservation, user: create(:user, role: :member), type_of_reservation: Reservation::EXTERNE_NUTZUNG)

    assert_predicate for_owner, :valid?
    assert_not for_member.valid?
    assert_includes for_member.errors, :type_of_reservation
  end

  private

  def member_fee(start, finish, **)
    fee(:member, start, finish, **)
  end

  def owner_fee(start, finish, **)
    fee(:owner, start, finish, **)
  end

  def external_fee(start, finish)
    owner_fee(start, finish, type_of_reservation: Reservation::EXTERNE_NUTZUNG)
  end

  def fee(role, start, finish, **)
    build(:reservation, user: build(:user, role: role), start: at(start), finish: at(finish), **).billed_fee
  end
end
