# frozen_string_literal: true

require "test_helper"

class TariffControllerSpecTest < ActionDispatch::IntegrationTest
  test "the yearly statement lists the stays of an owner free of charge" do
    olga = login_as_owner(name: "Olga")
    create(:reservation, user: olga, start: at("2026-03-01 10:00"), finish: at("2026-03-03 10:00"), is_exclusive: true)
    create(:reservation, user: olga, start: at("2026-04-01 10:00"), finish: at("2026-04-05 10:00"), is_exclusive: false)

    get abrechnung_jahresstatistik_path(year: 2026)

    assert_includes report_rows, [ "Olga", "2", "0.-" ]
  end

  test "the user report lists the hours of an owner free of charge" do
    olga = login_as_owner(name: "Olga")
    create(:reservation, user: olga, start: at("2026-03-01 10:00"), finish: at("2026-03-01 15:00"), is_exclusive: true)

    get abrechnung_benutzer_path(id: olga.id, year: 2026)

    _period, duration, _type, cost = report_rows.sole

    assert_match(/5/, duration)
    assert_equal "0.-", cost
  end

  test "the reports and the own overview show started hours as decimals" do
    member = login_as_user
    reserve_mixed_durations(member)

    [ abrechnung_detailliste_path(year: 2026), abrechnung_benutzer_path(id: member.id, year: 2026) ].each do |report|
      get report

      assert_equal [ "8h", "8.5h", "8.33h", "1d 19.5h" ], report_rows.flatten.grep(/\dh\z/)
    end

    travel_to(at("2026-12-15 12:00")) { get account_reservations_path }

    assert_equal [ "8h", "8.5h", "8.33h", "1d 19.5h" ].sort, css_select("td").map { |cell| cell.text.strip }.grep(/\dh\z/).sort
  end

  test "the user report totals the exact durations" do
    member = login_as_user
    %w[2026-07-01 2026-07-02 2026-07-03].each do |day|
      create(:reservation, user: member, start: at("#{day} 12:00"), finish: at("#{day} 20:20"))
    end

    get abrechnung_benutzer_path(id: member.id, year: 2026)

    assert_includes css_select("table.nutzungen > tfoot td").map { |cell| cell.text.strip }, "1d 01h"
  end

  test "the excel reports contain the exact hours" do
    member = login_as_user
    create(:reservation, user: member, start: at("2026-07-01 12:00"), finish: at("2026-07-01 20:30"))

    [ abrechnung_detailliste_path(year: 2026, format: :xlsx),
      abrechnung_benutzer_path(id: member.id, year: 2026, format: :xlsx) ].each do |report|
      get report

      assert_includes worksheet_xml(response.body), "<v>8.5</v>"
    end
  end

  test "the yearly statement charges external use to the owner it is reserved for" do
    olga = login_as_owner(name: "Olga")
    create(:reservation, user: olga, start: at("2026-03-01 10:00"), finish: at("2026-03-03 10:00"))
    create(:reservation, user: olga, start: at("2026-07-03 14:00"), finish: at("2026-07-05 11:00"),
                         type_of_reservation: Reservation::EXTERNE_NUTZUNG)

    get abrechnung_jahresstatistik_path(year: 2026)

    assert_includes report_rows, [ "Olga", "2", "150.-" ]
  end

  test "a new reservation is preset to a stay" do
    login_as_user

    get new_reservation_path

    assert_selected_type "Aufenthalt"
  end

  test "editing a reservation of a former stay type presets it to a stay" do
    reservation = store_former_type("Ferienaufenthalt", user: login_as_user)

    get edit_reservation_path(reservation)

    assert_not_includes offered_types, "Ferienaufenthalt"
    assert_selected_type "Aufenthalt"
  end

  test "editing keeps a big event selected" do
    reservation = create(:reservation, user: login_as_user, type_of_reservation: Reservation::GROSSANLASS)

    get edit_reservation_path(reservation)

    assert_selected_type "Grossanlass"
  end

  test "the reports show stored former types under their old name" do
    member = login_as_user
    store_former_type("Kurzaufenthalt", user: member, is_exclusive: true,
                                        start: at("2026-07-04 12:00"), finish: at("2026-07-10 12:00"))

    [ abrechnung_detailliste_path(year: 2026), abrechnung_benutzer_path(id: member.id, year: 2026) ].each do |report|
      get report

      assert_includes report_rows.sole, "Kurzaufenthalt, exklusiv"
    end
  end

  test "the reports mark an exclusive stay" do
    member = login_as_user
    create(:reservation, user: member, type_of_reservation: "Aufenthalt", is_exclusive: true)

    [ abrechnung_detailliste_path(year: 2019), abrechnung_benutzer_path(id: member.id, year: 2019) ].each do |report|
      get report

      assert_includes report_rows.sole, "Aufenthalt, exklusiv"
    end
  end

  test "owners choose between stay, big event and external use" do
    login_as_owner

    get new_reservation_path

    assert_equal [ "Aufenthalt", "Grossanlass", "Nutzung durch Dritte" ], offered_types
  end

  test "members choose between stay and big event" do
    login_as_user

    get new_reservation_path

    assert_equal %w[Aufenthalt Grossanlass], offered_types
  end

  test "a member cannot submit an external use" do
    member = login_as_user

    assert_no_difference -> { Reservation.count } do
      submit_external_use_for(member)
    end
    assert_response :unprocessable_content
  end

  test "an owner cannot submit an external use for a member" do
    login_as_owner

    assert_no_difference -> { Reservation.count } do
      submit_external_use_for(create(:user, role: :member))
    end
    assert_response :unprocessable_content
    assert_select "#error_explanation li", text: /Reservations-Typ/
    assert_selected_type "Nutzung durch Dritte"
  end

  test "an owner can submit an external use for another owner" do
    login_as_owner

    assert_difference -> { Reservation.count }, 1 do
      submit_external_use_for(create(:user, role: :owner))
    end
  end

  private

  def report_rows
    css_select("table.nutzungen > tbody > tr").map { |row| row.css("td").map { |cell| cell.text.strip } }
  end

  def reserve_mixed_durations(user)
    create(:reservation, user: user, start: at("2026-07-01 12:00"), finish: at("2026-07-01 20:00"))
    create(:reservation, user: user, start: at("2026-07-02 12:00"), finish: at("2026-07-02 20:30"))
    create(:reservation, user: user, start: at("2026-07-03 12:00"), finish: at("2026-07-03 20:20"))
    create(:reservation, user: user, start: at("2026-07-04 12:00"), finish: at("2026-07-06 07:30"))
  end

  def worksheet_xml(xlsx_body)
    Zip::File.open_buffer(StringIO.new(xlsx_body)).read("xl/worksheets/sheet1.xml")
  end

  def offered_types
    css_select("#reservation_type_of_reservation option").pluck("value").compact_blank
  end

  def assert_selected_type(type)
    assert_select "#reservation_type_of_reservation option[selected]", count: 1, text: type
  end

  def store_former_type(type, **)
    build(:reservation, type_of_reservation: type, **).tap { |reservation| reservation.save!(validate: false) }
  end

  def submit_external_use_for(user)
    post reservations_path, params: { reservation: {
      user_id: user.id, start: "2026-07-03T14:00", finish: "2026-07-05T11:00",
      type_of_reservation: Reservation::EXTERNE_NUTZUNG, is_exclusive: true
    } }
  end
end
