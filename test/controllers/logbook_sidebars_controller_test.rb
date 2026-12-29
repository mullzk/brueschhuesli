# frozen_string_literal: true

require "test_helper"

class LogbookSidebarsControllerTest < ActionDispatch::IntegrationTest
  setup { login_as_user }

  # Safari drops cookies written by JavaScript after seven days, so the
  # server has to set this one.
  test "closing the sidebar keeps it closed for more than a year" do
    entry = create(:log_entry)
    get root_path

    seen_id = css_select("aside.logbook form[action='#{logbook_sidebar_path}'] input[name='seen_id']").sole["value"]

    assert_equal entry.id.to_s, seen_id

    patch logbook_sidebar_path, params: { seen_id: seen_id }

    assert_response :no_content
    assert_operator seen_cookie_expiry, :>, 1.year.from_now

    get root_path

    assert_select "aside.logbook[hidden]"
  end

  private

  def seen_cookie_expiry
    cookie = Array(response.headers["Set-Cookie"]).flat_map(&:lines).grep(/\Alogbook_seen=/).sole
    Time.httpdate(cookie[/expires=([^;]+)/i, 1])
  end
end
