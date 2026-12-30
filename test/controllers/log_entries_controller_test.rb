# frozen_string_literal: true

require "test_helper"

class LogEntriesControllerTest < ActionDispatch::IntegrationTest
  SIDEBAR = { "Turbo-Frame" => LogbookSidebar::FRAME_ID }.freeze

  setup { @user = login_as_user }

  test "changes made in the sidebar lead back to the sidebar" do
    entry = create(:log_entry)

    post log_entries_path, params: { log_entry: { text: "Tee fehlt" } }, headers: SIDEBAR

    assert_redirected_to logbook_sidebar_path

    post log_entry_completion_path(entry), headers: SIDEBAR

    assert_redirected_to logbook_sidebar_path
  end

  test "entries are edited and deleted on the logbook page only" do
    create(:log_entry)

    get log_entries_path

    assert_select ".log-entry [title='Bearbeiten']", count: 1
    assert_select ".log-entry [title='Löschen']", count: 1

    get root_path

    assert_select "aside.logbook .log-entry [title='Abhaken']", count: 1
    assert_select "aside.logbook .log-entry__actions", count: 0
  end

  test "changes made on the logbook page lead back to the page of the entry" do
    40.times { |age| create(:log_entry, created_at: age.hours.ago) }
    oldest = create(:log_entry, created_at: 1.year.ago)

    patch log_entry_path(oldest), params: { log_entry: { text: "Korrigiert" } }

    assert_redirected_to log_entries_path(page: 2)

    delete log_entry_path(oldest)

    assert_redirected_to log_entries_path
  end

  test "an entry is edited in place" do
    entry = create(:log_entry, text: "Honig fehlt")

    get edit_log_entry_path(entry)

    assert_select "#logbook_page .log-entry--editing input[value=?]", "Honig fehlt"
  end

  test "rejected input is shown again with an explanation" do
    entry = create(:log_entry)

    post log_entries_path, params: { log_entry: { text: " " } }, headers: SIDEBAR

    assert_response :unprocessable_content
    assert_select "turbo-frame#logbook_sidebar .log-form__errors", text: /Text muss ausgefüllt werden/

    patch log_entry_path(entry), params: { log_entry: { text: " " } }

    assert_response :unprocessable_content
    assert_select ".log-entry--editing .log-form__errors", text: /Text muss ausgefüllt werden/
  end

  test "working on an entry deleted meanwhile leads to the current list" do
    entry = create(:log_entry)
    entry.destroy

    post log_entry_completion_path(entry), headers: SIDEBAR

    assert_redirected_to logbook_sidebar_path

    delete log_entry_completion_path(entry)

    assert_redirected_to log_entries_path

    get edit_log_entry_path(entry)

    assert_redirected_to log_entries_path

    patch log_entry_path(entry), params: { log_entry: { text: "Korrigiert" } }

    assert_redirected_to log_entries_path

    delete log_entry_path(entry)

    assert_redirected_to log_entries_path
  end

  test "checking off and reopening lead back to the page the entry was on" do
    40.times { |age| create(:log_entry, created_at: age.hours.ago) }
    oldest = create(:log_entry, created_at: 1.year.ago)
    newest = LogEntry.newest_first.first

    post log_entry_completion_path(newest)

    assert_redirected_to log_entries_path

    delete log_entry_completion_path(newest)

    assert_redirected_to log_entries_path(page: 2)

    post log_entry_completion_path(oldest)

    assert_redirected_to log_entries_path(page: 2)
  end

  test "an odd page number shows an existing page" do
    create(:log_entry)

    [ "0", "-3", "99", "abc" ].each do |page|
      get log_entries_path(page: page)

      assert_select ".log-entry", count: 1
    end
  end

  test "deleting users keeps their entries" do
    entry = create(:log_entry, user: @user, author_name: @user.name)
    @user.destroy

    assert_nil entry.reload.user_id
  end

  test "an own entry does not hide an unseen one from somebody else" do
    cookies[:logbook_seen] = "0"
    create(:log_entry, text: "Von jemand anderem")

    post log_entries_path, params: { log_entry: { text: "Eigener" } }

    assert_equal "0", cookies[:logbook_seen]

    get root_path

    assert_select "aside.logbook:not([hidden])"
  end

  test "the entry date follows the Swiss clock" do
    create(:log_entry, created_at: Time.utc(2026, 7, 4, 23, 0))

    get log_entries_path

    assert_select ".log-entry__meta", text: /05\.07\.2026/
  end
end
