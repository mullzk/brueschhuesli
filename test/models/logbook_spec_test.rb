# frozen_string_literal: true

require "test_helper"

class LogbookModelSpecTest < ActiveSupport::TestCase
  setup { travel_to Time.utc(2026, 7, 10, 10, 0) }

  test "the sidebar keeps every open action, no matter how old or how many" do
    old = create(:log_entry, :action, created_at: 2.years.ago)
    recent = Array.new(12) { create(:log_entry, :action) }

    assert_equal [ old, *recent ].to_set, LogEntry.current.to_set
  end

  test "the sidebar shows the five newest infos" do
    infos = (1..6).map { |days| create(:log_entry, :info, created_at: days.days.ago) }

    assert_equal infos.first(5), LogEntry.current.to_a
  end

  test "open actions do not displace infos" do
    infos = (1..5).map { |days| create(:log_entry, :info, created_at: days.days.ago) }
    create_list(:log_entry, 10, :action)

    assert_empty infos - LogEntry.current.to_a
  end

  test "the sidebar drops infos older than 180 days" do
    create(:log_entry, :info, created_at: 181.days.ago)
    recent = create(:log_entry, :info, created_at: 179.days.ago)

    assert_equal [ recent ], LogEntry.current.to_a
  end

  test "the sidebar mixes actions and infos, newest first" do
    oldest = create(:log_entry, :action, created_at: 3.days.ago)
    middle = create(:log_entry, :info, created_at: 2.days.ago)
    newest = create(:log_entry, :action, created_at: 1.day.ago)

    assert_equal [ newest, middle, oldest ], LogEntry.current.to_a
  end

  test "a done action leaves the sidebar and returns once it is open again" do
    entry = create(:log_entry, :done)

    assert_empty LogEntry.current

    entry.update!(done_at: nil, done_by_name: nil)

    assert_equal [ entry ], LogEntry.current.to_a
  end

  test "an entry needs a text and an author" do
    assert_not build(:log_entry, text: " ").valid?
    assert_not build(:log_entry, author_name: " ").valid?
  end

  test "a text holds at most 500 characters" do
    assert_predicate build(:log_entry, text: "a" * 500), :valid?
    assert_not build(:log_entry, text: "a" * 501).valid?
  end

  test "turning a done action into an info drops the check mark" do
    entry = create(:log_entry, :done)

    entry.update!(kind: "info")

    assert_nil entry.reload.done_at
    assert_nil entry.done_by_name
  end

  test "entries outlive their author and keep the name" do
    author = create(:user, name: "Vera")
    entry = create(:log_entry, user: author, author_name: "Vera")

    assert author.destroy
    assert_equal "Vera", entry.reload.author_name
  end

  # Reservations store the Swiss wall clock as if it were UTC, so 10:00 UTC
  # in July has to be compared as 12:00.
  test "the ongoing reservation has begun and not yet ended by the Swiss clock" do
    create(:reservation, start: at("2026-07-09 12:00"), finish: at("2026-07-10 11:30"))
    ongoing = create(:reservation, start: at("2026-07-10 11:30"), finish: at("2026-07-11 12:00"))

    assert_equal ongoing, Reservation.ongoing
  end

  test "a reservation that has begun by the Swiss clock is not the next visit" do
    create(:reservation, start: at("2026-07-10 11:30"), finish: at("2026-07-10 18:00"))
    following = create(:reservation, start: at("2026-07-10 18:00"), finish: at("2026-07-11 12:00"))

    assert_equal following, Reservation.next_visit
  end

  test "there is no ongoing reservation while the house is empty" do
    create(:reservation, start: at("2026-07-08 12:00"), finish: at("2026-07-09 12:00"))
    create(:reservation, start: at("2026-07-11 12:00"), finish: at("2026-07-12 12:00"))

    assert_nil Reservation.ongoing
  end

  test "the next visit is the first reservation that has not begun" do
    create(:reservation, start: at("2026-07-09 12:00"), finish: at("2026-07-11 12:00"))
    create(:reservation, start: at("2026-07-20 12:00"), finish: at("2026-07-21 12:00"))
    following = create(:reservation, start: at("2026-07-11 18:00"), finish: at("2026-07-13 12:00"))

    assert_equal following, Reservation.next_visit
  end

  test "there is no next visit without an upcoming reservation" do
    create(:reservation, start: at("2026-07-09 12:00"), finish: at("2026-07-11 12:00"))

    assert_nil Reservation.next_visit
  end

  test "a visitor goes by the name of the person the reservation is for" do
    vera = create(:user, name: "Vera")

    assert_equal "Vera", build(:reservation, user: vera).visitor_name
    assert_equal "Vera", build(:reservation, user: vera, type_of_reservation: Reservation::GROSSANLASS).visitor_name
  end

  test "an external visitor goes by the name of the owner in parentheses" do
    olga = create(:user, name: "Olga", role: :owner)

    assert_equal "Extern (Olga)", build(:reservation, user: olga, type_of_reservation: Reservation::EXTERNE_NUTZUNG).visitor_name
  end
end
