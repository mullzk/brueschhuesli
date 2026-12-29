# frozen_string_literal: true

require "application_system_test_case"

class LogbookSystemSpecTest < ApplicationSystemTestCase
  HOUSE_TOKEN = "a-long-random-house-token"

  test "the sidebar is open at first, stays closed once closed and reopens by button" do
    create(:log_entry, text: "Honig fehlt")
    sign_in_as

    assert_selector "aside.logbook", text: "Honig fehlt"

    close_logbook
    visit root_path

    assert_logbook_closed

    click_button "Logbuch öffnen"

    assert_selector "aside.logbook", text: "Honig fehlt"
  end

  test "a new entry reopens the sidebar once" do
    sign_in_as
    close_logbook
    create(:log_entry, text: "Honig fehlt")
    visit root_path

    assert_selector "aside.logbook", text: "Honig fehlt"

    close_logbook
    visit root_path

    assert_logbook_closed
  end

  test "edited, reopened and already done entries do not reopen the sidebar" do
    edited = create(:log_entry)
    reopened = create(:log_entry, :done)
    sign_in_as
    close_logbook
    edited.update!(text: "Honig und Tee fehlen")
    reopened.update!(done_at: nil, done_by_name: nil)
    create(:log_entry, :done)
    visit root_path

    assert_logbook_closed
  end

  test "an own entry does not reopen the sidebar" do
    sign_in_as
    close_logbook
    click_link "Logbuch"
    write_entry "Honig fehlt"

    assert_selector ".log-entry", text: "Honig fehlt"

    visit root_path

    assert_logbook_closed
  end

  test "the house login finds the sidebar open after every login" do
    house = create(:user, name: "haus", role: :shared_account, password: HOUSE_TOKEN)
    sign_in_to_house(house)
    close_logbook
    visit root_path

    assert_logbook_closed

    click_link "Abmelden"

    assert_no_link "Abmelden"

    sign_in_to_house(house)

    assert_selector "aside.logbook"
  end

  test "the house login ignores entries from the same device only" do
    house = create(:user, name: "haus", role: :shared_account, password: HOUSE_TOKEN)
    sign_in_to_house(house)
    close_logbook
    click_link "Logbuch"
    fill_in "log_entry[author_name]", with: "Peppo"
    write_entry "Honig fehlt"

    assert_selector ".log-entry", text: "Honig fehlt"

    visit root_path

    assert_logbook_closed

    create(:log_entry, text: "Tee fehlt", user: house)
    visit root_path

    assert_selector "aside.logbook", text: "Tee fehlt"
  end

  test "the menu leads to the logbook page and leaves the sidebar closed" do
    sign_in_as
    close_logbook
    click_link "Logbuch"

    assert_current_path log_entries_path

    visit root_path

    assert_logbook_closed
  end

  test "working in the sidebar leaves the calendar where it is" do
    sign_in_as
    execute_script("document.querySelector('#reservationskalender').dataset.untouched = 'yes'; window.scrollTo(0, 200)")

    within("aside.logbook") { write_entry "Honig fehlt" }

    assert_selector "aside.logbook .log-entry", text: "Honig fehlt"
    assert_calendar_untouched

    within("aside.logbook .log-entry") { click_on "Abhaken" }

    assert_no_selector "aside.logbook .log-entry"
    assert_calendar_untouched
  end

  test "checking off an entry deleted meanwhile removes it from the sidebar" do
    entry = create(:log_entry, text: "Honig fehlt")
    sign_in_as
    entry.destroy
    within("aside.logbook .log-entry") { click_on "Abhaken" }

    assert_no_selector "aside.logbook .log-entry"
    assert_selector "aside.logbook", text: "Keine Einträge."
  end

  test "an expired session leads from the sidebar to the login" do
    sign_in_as
    Session.delete_all
    within("aside.logbook") { write_entry "Honig fehlt" }

    assert_button "Login"
    assert_current_path new_session_path
  end

  test "an expired session leads from a day in the calendar to the login" do
    sign_in_as
    Session.delete_all
    first(".calendar__cell--free").click

    assert_button "Login"
    assert_current_path new_session_path
  end

  test "entries are edited and deleted in place on the logbook page" do
    create(:log_entry, text: "Honig fehlt")
    sign_in_as
    click_link "Logbuch"
    within(".log-entry") { click_on "Bearbeiten" }
    within(".log-entry--editing") do
      fill_in "log_entry[text]", with: "Honig und Tee fehlen"
      click_on "Speichern"
    end

    assert_selector ".log-entry__text", text: "Honig und Tee fehlen"

    within(".log-entry") { accept_confirm { click_on "Löschen" } }

    assert_no_selector ".log-entry"
  end

  test "the number of open actions in the menu follows the changes in the sidebar" do
    sign_in_as
    within("aside.logbook") { write_entry "Honig fehlt" }

    assert_selector ".site-nav__badge", text: "1"

    within("aside.logbook .log-entry") { click_on "Abhaken" }

    assert_no_selector ".site-nav__badge"
  end

  test "a check mark can be taken back on the logbook page" do
    create(:log_entry, :done, text: "Honig fehlt")
    sign_in_as
    click_link "Logbuch"
    within(".log-entry--done") { click_on "Häkchen zurücknehmen" }

    assert_no_selector ".log-entry--done"
    assert_selector ".log-entry", text: "Honig fehlt"
  end

  test "on the desktop the sidebar sits beside the calendar and follows the scrolling" do
    sign_in_as

    assert_operator box("aside.logbook")["left"], :>=, box("#reservationskalender")["right"]

    execute_script("window.scrollTo(0, 200)")

    assert_operator box("aside.logbook")["top"], :>=, box(".site-header")["bottom"]

    narrow = box("#reservationskalender")["width"]
    close_logbook

    assert_operator box("#reservationskalender")["width"], :>, narrow
  end

  test "on a phone the logbook is a banner above the calendar" do
    resize_to(:mobile)
    create(:log_entry, text: "Donaudampfschifffahrtsgesellschaftskapitänsmützenhalterung")
    sign_in_as

    assert_operator box("aside.logbook")["bottom"], :<=, box("#reservationskalender")["top"]
    assert_no_horizontal_scrolling

    assert_text "Zum Kalender"

    close_logbook

    assert_no_text "Zum Kalender"

    within(".site-header") { click_button "Logbuch öffnen" }

    assert_selector "aside.logbook"
  end

  test "on a phone the edit form stays within its entry" do
    resize_to(:mobile)
    create(:log_entry)
    sign_in_as
    visit log_entries_path
    within(".log-entry") { click_on "Bearbeiten" }

    assert_operator box(".log-entry--editing .log-form__text")["right"], :<=, box(".log-entry--editing")["right"]
    assert_no_horizontal_scrolling
  end

  test "on a phone a new entry reopens the banner" do
    resize_to(:mobile)
    sign_in_as
    close_logbook
    create(:log_entry, text: "Honig fehlt")
    visit root_path

    assert_selector "aside.logbook", text: "Honig fehlt"
  end

  test "on a phone the title bar opens the banner on the calendar page only" do
    resize_to(:mobile)
    sign_in_as
    close_logbook
    visit log_entries_path

    assert_selector ".site-header"
    assert_no_button "Logbuch öffnen"
  end

  test "text, kind and button of a new entry are equally high" do
    sign_in_as

    fields = [ "input[name='log_entry[text]']", "select[name='log_entry[kind]']", "[title='Eintragen']" ]
    heights = fields.map { |field| box("aside.logbook #{field}")["height"].round }

    assert_equal 1, heights.uniq.size, "heights: #{heights}"
  end

  test "the house login gets a second line for name, kind and button" do
    sign_in_to_house(create(:user, name: "haus", role: :shared_account, password: HOUSE_TOKEN))

    text = box("aside.logbook input[name='log_entry[text]']")
    fields = [ "input[name='log_entry[author_name]']", "select[name='log_entry[kind]']", "[title='Eintragen']" ]
    second_line = fields.map { |field| box("aside.logbook #{field}") }

    second_line.each { |field| assert_operator field["top"], :>=, text["bottom"] }
    second_line.each_cons(2) { |left, right| assert_operator left["right"], :<=, right["left"] }
  end

  private

  def sign_in_to_house(house)
    visit "#{local_login_path(house.name)}##{HOUSE_TOKEN}"

    assert_selector ".calendar"
  end

  def close_logbook
    click_button "Logbuch zuklappen"

    assert_no_selector "aside.logbook"
  end

  def assert_logbook_closed
    assert_button "Logbuch öffnen"
    assert_no_selector "aside.logbook"
  end

  def write_entry(text, kind: "Todo")
    fill_in "log_entry[text]", with: text
    select kind, from: "log_entry[kind]"
    click_button "Eintragen"
  end

  def assert_calendar_untouched
    assert_selector "#reservationskalender[data-untouched=yes]"
    assert_equal 200, evaluate_script("Math.round(window.scrollY)")
  end

  def box(selector)
    find(selector)
    evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().toJSON()")
  end
end
