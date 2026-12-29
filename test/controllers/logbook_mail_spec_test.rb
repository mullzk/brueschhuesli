# frozen_string_literal: true

require "test_helper"

class LogbookMailSpecTest < ActionDispatch::IntegrationTest
  setup do
    stub_smtp_credentials
    travel_to Time.utc(2026, 7, 10, 10, 0)
    ActionMailer::Base.deliveries.clear
  end

  test "every new action and every new info sends one mail to the next visitor" do
    reserve_for(create(:user, email: "later@example.com"), from: "2026-07-20 12:00", to: "2026-07-21 12:00")
    reserve_for(create(:user, email: "next@example.com"), from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    sign_in("Roman")

    %w[action info].each do |kind|
      ActionMailer::Base.deliveries.clear
      write_entry("Honig fehlt", kind: kind)

      assert_equal [ [ "next@example.com" ] ], recipients
    end
  end

  test "the mail contains kind, text and author and links to the logbook" do
    reserve_for(create(:user), from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    sign_in("Roman")

    { "action" => "Todo", "info" => "Info" }.each do |kind, label|
      write_entry("Honig fehlt", kind: kind)

      mail_bodies.each do |body|
        [ label, "Honig fehlt", "Roman", log_entries_url ].each { |part| assert_includes body, part }
      end
    end
  end

  test "text and author are never sent as markup" do
    reserve_for(create(:user), from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    sign_in("Haus", role: :shared_account)

    write_entry("<b>Honig</b>", author_name: "<i>Peppo</i>")

    html = ActionMailer::Base.deliveries.sole.html_part.decoded

    assert_includes html, "&lt;b&gt;Honig&lt;/b&gt;"
    assert_includes html, "&lt;i&gt;Peppo&lt;/i&gt;"
  end

  test "without an upcoming reservation nobody gets a mail" do
    reserve_for(create(:user), from: "2026-07-08 12:00", to: "2026-07-09 12:00")
    reserve_for(create(:user), from: "2026-07-09 12:00", to: "2026-07-11 12:00")
    sign_in("Roman")

    write_entry("Honig fehlt")

    assert_equal 1, LogEntry.count
    assert_empty recipients
  end

  test "for an external use the mail goes to the owner it is reserved for" do
    olga = create(:user, role: :owner, email: "olga@example.com")
    reserve_for(olga, from: "2026-07-12 12:00", to: "2026-07-13 12:00",
                      type_of_reservation: Reservation::EXTERNE_NUTZUNG)
    sign_in("Roman")

    write_entry("Honig fehlt")

    assert_equal [ [ "olga@example.com" ] ], recipients
  end

  test "an entry by the next visitors themselves sends no mail, not even to the visitor after them" do
    reserve_for(sign_in("Vera"), from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    reserve_for(create(:user), from: "2026-07-20 12:00", to: "2026-07-21 12:00")

    write_entry("Honig fehlt")

    assert_equal 1, LogEntry.count
    assert_empty recipients
  end

  test "an entry by the house login sends a mail even under the name of the next visitor" do
    vera = create(:user, name: "Vera", email: "vera@example.com")
    reserve_for(vera, from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    sign_in("Haus", role: :shared_account)

    write_entry("Honig fehlt", author_name: "Vera")

    assert_equal [ [ "vera@example.com" ] ], recipients
  end

  test "editing, checking off, reopening and deleting send no mail" do
    reserve_for(create(:user), from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    entry = create(:log_entry, :action)
    sign_in("Roman")

    patch log_entry_path(entry), params: { log_entry: { text: "Honig und Tee fehlen" } }
    post log_entry_completion_path(entry)
    delete log_entry_completion_path(entry)
    delete log_entry_path(entry)

    assert_not LogEntry.exists?(entry.id)
    assert_empty recipients
  end

  test "becoming the next visitor by a new reservation sends no mail" do
    create(:log_entry, :action)
    vera = sign_in("Vera")

    post reservations_path, params: { reservation: {
      user_id: vera.id, start: "2026-07-15T14:00", finish: "2026-07-17T11:00",
      type_of_reservation: Reservation::AUFENTHALT, is_exclusive: true
    } }

    assert_equal vera, Reservation.next_visit.user
    assert_empty recipients
  end

  test "a rejected entry sends no mail" do
    reserve_for(create(:user), from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    sign_in("Roman")

    write_entry("")

    assert_response :unprocessable_content
    assert_empty recipients
  end

  test "entries over the rate limit send no mail" do
    reserve_for(create(:user), from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    sign_in("Roman")

    21.times { |number| write_entry("Nummer #{number}") }

    assert_response :too_many_requests
    assert_equal 20, recipients.size
  end

  test "a failed delivery keeps the entry and is logged" do
    reserve_for(create(:user), from: "2026-07-12 12:00", to: "2026-07-13 12:00")
    sign_in("Roman")
    Mail::TestMailer.any_instance.stubs(:deliver!).raises(Net::OpenTimeout, "smtp down")
    Rails.logger.expects(:error).with(includes("smtp down"))

    write_entry("Honig fehlt")

    assert_redirected_to log_entries_path
    assert_equal "Honig fehlt", LogEntry.sole.text
  end

  private

  def sign_in(name, role: :member)
    user = create(:user, name: name, role: role)
    post session_path, params: { name: name, password: "correct horse battery" }
    user
  end

  def reserve_for(user, from:, to:, **)
    create(:reservation, user: user, start: at(from), finish: at(to), **)
  end

  def write_entry(text, kind: "action", **attributes)
    post log_entries_path, params: { log_entry: { text: text, kind: kind, **attributes } }
  end

  def recipients
    ActionMailer::Base.deliveries.map(&:to)
  end

  def mail_bodies
    mail = ActionMailer::Base.deliveries.last
    [ mail.text_part, mail.html_part ].map(&:decoded)
  end
end
