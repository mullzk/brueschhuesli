# frozen_string_literal: true

require "test_helper"

class LogbookControllerSpecTest < ActionDispatch::IntegrationTest
  setup { travel_to Time.utc(2026, 7, 10, 10, 0) }

  test "the logbook lives at /logbuch" do
    assert_equal "/logbuch", log_entries_path
  end

  test "without a login the logbook is neither readable nor writable" do
    create(:log_entry, text: "Honig fehlt")

    get log_entries_path

    assert_redirected_to new_session_path
    assert_no_difference(-> { LogEntry.count }) { write_entry("Eingeschlichen") }

    get new_session_path

    assert_not_includes response.body, "Honig fehlt"
  end

  test "every login may write, edit, check off, reopen and delete any entry" do
    %i[owner member external shared_account].each do |role|
      sign_in("Login #{role}", role: role)
      foreign = create(:log_entry, :action, text: "Von jemand anderem")

      assert_difference(-> { LogEntry.count }, 1) { write_entry("Neu", author_name: "Gast") }

      patch log_entry_path(foreign), params: { log_entry: { text: "Korrigiert" } }

      assert_equal "Korrigiert", foreign.reload.text

      post log_entry_completion_path(foreign)

      assert_not_nil foreign.reload.done_at

      delete log_entry_completion_path(foreign)

      assert_nil foreign.reload.done_at

      delete log_entry_path(foreign)

      assert_not LogEntry.exists?(foreign.id)
    end
  end

  test "every login finds the logbook with the number of open actions in the menu" do
    create_list(:log_entry, 2, :action)
    create(:log_entry, :done)
    create(:log_entry, :info)

    %i[owner member external shared_account].each do |role|
      sign_in("Login #{role}", role: role)

      [ root_path, log_entries_path ].each do |page|
        get page

        assert_select ".site-nav__menu a[href=?]", log_entries_path, text: /\ALogbuch\s*2\z/
      end
    end
  end

  test "the logbook page lists open actions first, then infos and done actions, each newest first" do
    create(:log_entry, :info, text: "Uralte Info", created_at: 3.years.ago)
    create(:log_entry, :action, text: "Alte offene Aktion", created_at: 2.years.ago)
    create(:log_entry, :done, text: "Erledigte Aktion", created_at: 3.days.ago)
    create(:log_entry, :action, text: "Offene Aktion", created_at: 2.days.ago)
    create(:log_entry, :info, text: "Neue Info", created_at: 1.day.ago)
    sign_in("Vera")

    get log_entries_path

    assert_equal [ "Offene Aktion", "Alte offene Aktion", "Neue Info", "Erledigte Aktion", "Uralte Info" ], listed_texts
  end

  test "editing keeps an entry in its place, checking off moves it below the open ones" do
    create(:log_entry, text: "Neuer", created_at: 1.day.ago)
    middle = create(:log_entry, text: "Mittlerer", created_at: 2.days.ago)
    create(:log_entry, text: "Älter", created_at: 3.days.ago)
    sign_in("Vera")

    patch log_entry_path(middle), params: { log_entry: { text: "Korrigiert" } }
    get log_entries_path

    assert_equal %w[Neuer Korrigiert Älter], listed_texts

    post log_entry_completion_path(middle)
    get log_entries_path

    assert_equal %w[Neuer Älter Korrigiert], listed_texts
  end

  test "the logbook page shows 40 entries at a time" do
    41.times { |age| create(:log_entry, text: "Eintrag #{age}", created_at: age.hours.ago) }
    sign_in("Vera")

    get log_entries_path

    assert_equal 40, listed_texts.size
    assert_select "a[href=?]", log_entries_path(page: 2)

    get log_entries_path(page: 2)

    assert_equal [ "Eintrag 40" ], listed_texts
  end

  test "a done action shows who checked it off and when" do
    create(:log_entry, :done, done_by_name: "Roman", done_at: Time.utc(2026, 7, 4, 10, 0))
    sign_in("Vera")

    get log_entries_path

    assert_select ".log-entry--done", text: /Roman/
    assert_select ".log-entry--done", text: /0?4\.\s?(0?7\.|Juli)/
  end

  test "a personal login writes under its own name" do
    vera = sign_in("Vera")

    get log_entries_path

    assert_select "input[name='log_entry[author_name]']", count: 0

    write_entry("Honig fehlt", author_name: "Jemand anderes")

    assert_equal "Vera", LogEntry.sole.author_name
    assert_equal vera, LogEntry.sole.user
  end

  test "a personal login checks off under its own name" do
    entry = create(:log_entry, :action)
    sign_in("Roman")

    post log_entry_completion_path(entry)

    assert_equal "Roman", entry.reload.done_by_name
    assert_equal Time.current, entry.done_at

    delete log_entry_completion_path(entry)

    assert_nil entry.reload.done_by_name
  end

  test "an info cannot be checked off" do
    info = create(:log_entry, :info)
    sign_in("Vera")

    post log_entry_completion_path(info)

    assert_nil info.reload.done_at
  end

  test "editing changes the text but not the author" do
    entry = create(:log_entry, author_name: "Vera")
    sign_in("Haus", role: :shared_account)

    patch log_entry_path(entry), params: { log_entry: { text: "Honig ist da", author_name: "Roman" } }

    assert_equal [ "Honig ist da", "Vera" ], entry.reload.values_at(:text, :author_name)
  end

  test "an invalid edit is rejected" do
    entry = create(:log_entry, text: "Honig fehlt")
    sign_in("Vera")

    patch log_entry_path(entry), params: { log_entry: { text: "" } }

    assert_response :unprocessable_content
    assert_equal "Honig fehlt", entry.reload.text
  end

  test "a text that is too long is rejected and stays in the form" do
    sign_in("Vera")

    assert_no_difference(-> { LogEntry.count }) { write_entry("a" * 501) }
    assert_response :unprocessable_content
    assert_select "input[name='log_entry[text]'][value=?]", "a" * 501
  end

  test "the house login is offered the name of the current visitor" do
    vera = create(:user, name: "Vera")
    create(:reservation, user: vera, start: at("2026-07-09 12:00"), finish: at("2026-07-11 12:00"))
    sign_in("Haus", role: :shared_account)

    [ root_path, log_entries_path ].each do |page|
      get page

      assert_equal "Vera", offered_author
    end
  end

  test "the house login is offered the owner of an external use" do
    olga = create(:user, name: "Olga", role: :owner)
    create(:reservation, user: olga, start: at("2026-07-09 12:00"), finish: at("2026-07-11 12:00"),
                         type_of_reservation: Reservation::EXTERNE_NUTZUNG)
    sign_in("Haus", role: :shared_account)

    get root_path

    assert_equal "Extern (Olga)", offered_author
  end

  test "the house login has to enter a name while nobody is there" do
    sign_in("Haus", role: :shared_account)

    get root_path

    assert_predicate offered_author, :blank?
    assert_no_difference(-> { LogEntry.count }) { write_entry("Honig fehlt", author_name: "") }
    assert_response :unprocessable_content
    assert_select "input[name='log_entry[text]'][value=?]", "Honig fehlt"
  end

  test "the house login may overwrite the offered name" do
    create(:reservation, start: at("2026-07-09 12:00"), finish: at("2026-07-11 12:00"))
    sign_in("Haus", role: :shared_account)

    write_entry("Honig fehlt", author_name: "Peppo")

    assert_equal "Peppo", LogEntry.sole.author_name
  end

  test "the house login checks off under the name of the current visitor" do
    vera = create(:user, name: "Vera")
    create(:reservation, user: vera, start: at("2026-07-09 12:00"), finish: at("2026-07-11 12:00"))
    entry = create(:log_entry, :action)
    sign_in("Haus", role: :shared_account)

    post log_entry_completion_path(entry)

    assert_equal "Vera", entry.reload.done_by_name
  end

  test "the house login checks off as Haus-Login while nobody is there" do
    entry = create(:log_entry, :action)
    sign_in("Haus", role: :shared_account)

    post log_entry_completion_path(entry)

    assert_equal "Haus-Login", entry.reload.done_by_name
  end

  test "only the calendar page has the sidebar" do
    create(:log_entry, :action, text: "Offene Aktion")
    create(:log_entry, :done, text: "Erledigte Aktion")
    sign_in("Vera")

    get root_path

    assert_select "aside.logbook .log-entry__text", count: 1, text: "Offene Aktion"

    [ account_path, log_entries_path ].each do |page|
      get page

      assert_select "aside.logbook", count: 0
    end
  end

  test "the sidebar names the next visitor" do
    vera = create(:user, name: "Vera")
    create(:reservation, user: vera, start: at("2026-07-12 12:00"), finish: at("2026-07-13 12:00"))
    sign_in("Roman")

    get root_path

    assert_select ".logbook__next", text: /Vera/
  end

  test "the sidebar tells the next visitors that it is their turn" do
    vera = sign_in("Vera")
    create(:reservation, user: vera, start: at("2026-07-12 12:00"), finish: at("2026-07-13 12:00"))
    create(:log_entry, :info)

    get root_path

    assert_select ".logbook__next", text: /Du bist als Nächstes/
  end

  test "the sidebar mentions open actions to the next visitors only if there are any" do
    vera = sign_in("Vera")
    create(:reservation, user: vera, start: at("2026-07-12 12:00"), finish: at("2026-07-13 12:00"))
    create(:log_entry, :info)

    get root_path

    assert_select ".logbook__next", text: /offene Todos/, count: 0

    create(:log_entry, :action)

    get root_path

    assert_select ".logbook__next", text: /offene Todos/
  end

  test "the sidebar does not tell the next visitors about their turn without current entries" do
    vera = sign_in("Vera")
    create(:reservation, user: vera, start: at("2026-07-12 12:00"), finish: at("2026-07-13 12:00"))
    create(:log_entry, :done)
    create(:log_entry, :info, created_at: 181.days.ago)

    get root_path

    assert_select "aside.logbook"
    assert_select ".logbook__next", count: 0
  end

  test "every new entry is an action and its kind is neither offered nor shown" do
    sign_in("Vera")
    write_entry("Honig fehlt")

    assert_predicate LogEntry.sole, :action?

    [ root_path, log_entries_path, edit_log_entry_path(LogEntry.sole) ].each do |page|
      get page

      assert_select "[name='log_entry[kind]']", count: 0
      assert_select ".log-entry", text: /Todo|Info/, count: 0
    end
  end

  test "texts and names are never rendered as markup" do
    create(:log_entry, text: "<b>Honig</b>", author_name: "<i>Vera</i>")
    sign_in("Vera")

    [ root_path, log_entries_path ].each do |page|
      get page

      assert_select ".log-entry__text", text: "<b>Honig</b>"
      assert_select ".log-entry b, .log-entry i", count: 0
    end
  end

  test "a login may write 20 entries within 20 minutes" do
    sign_in("Vera")
    20.times { |number| write_entry("Nummer #{number}") }

    assert_equal 20, LogEntry.count

    write_entry("Einer zu viel")

    assert_response :too_many_requests
    assert_equal 20, LogEntry.count
    assert_select "input[name='log_entry[text]'][value=?]", "Einer zu viel"

    sign_in("Roman")
    write_entry("Von einem anderen Login")

    assert_equal 21, LogEntry.count
  end

  test "rejected input does not count towards the limit" do
    sign_in("Haus", role: :shared_account)
    20.times { write_entry("Ohne Name", author_name: "") }

    assert_response :unprocessable_content

    20.times { |number| write_entry("Nummer #{number}", author_name: "Peppo") }

    assert_equal 20, LogEntry.count

    write_entry("Einer zu viel", author_name: "Peppo")

    assert_response :too_many_requests
  end

  test "after 20 minutes a login may write again" do
    sign_in("Vera")
    20.times { |number| write_entry("Nummer #{number}") }

    travel 21.minutes
    write_entry("Wieder erlaubt")

    assert_equal 21, LogEntry.count
  end

  test "reserving the next visit points to open actions" do
    create(:log_entry, :action)
    reserve_for(sign_in("Vera"))

    assert_match(/offene Todos/, flash[:notice])
  end

  test "reserving the next visit stays quiet without open actions" do
    create(:log_entry, :info)
    create(:log_entry, :done)
    reserve_for(sign_in("Vera"))

    assert_equal "Reservation wurde gespeichert", flash[:notice]
  end

  test "reserving a later visit stays quiet" do
    create(:log_entry, :action)
    create(:reservation, start: at("2026-07-11 12:00"), finish: at("2026-07-12 12:00"))
    reserve_for(sign_in("Vera"))

    assert_equal "Reservation wurde gespeichert", flash[:notice]
  end

  test "reserving for somebody else stays quiet" do
    create(:log_entry, :action)
    sign_in("Olga", role: :owner)
    reserve_for(create(:user, name: "Vera"))

    assert_equal "Reservation wurde gespeichert", flash[:notice]
  end

  private

  def sign_in(name, role: :member)
    responsible_user = create(:user, role: :owner) if role == :external
    user = create(:user, name: name, role: role, responsible_user: responsible_user)
    post session_path, params: { name: name, password: "correct horse battery" }
    user
  end

  def write_entry(text, **attributes)
    post log_entries_path, params: { log_entry: { text: text, **attributes } }
  end

  def reserve_for(user)
    post reservations_path, params: { reservation: {
      user_id: user.id, start: "2026-07-15T14:00", finish: "2026-07-17T11:00",
      type_of_reservation: Reservation::AUFENTHALT, is_exclusive: true
    } }
  end

  def listed_texts
    css_select(".log-entry__text").map { |text| text.text.strip }
  end

  def offered_author
    css_select("input[name='log_entry[author_name]']").sole["value"]
  end
end
