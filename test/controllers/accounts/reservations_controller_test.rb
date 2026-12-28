# frozen_string_literal: true

require "test_helper"

module Accounts
  class ReservationsControllerTest < ActionDispatch::IntegrationTest
    test "the navigation leads out of the account pages" do
      login_as_user

      get account_reservations_path

      assert_select "a.site-nav__link[href=?]", root_path, text: "Reservationen"
      assert_select "a.site-nav__link[href=?]", abrechnung_jahresstatistik_path, text: "Abrechnung"
    end

    test "sections without reservations are left out" do
      user = login_as_user
      create(:reservation, user: user, start: at("2026-07-01 10:00"), finish: at("2026-07-02 10:00"))

      travel_to(at("2026-06-15 12:00")) { get account_reservations_path }

      assert_select "h2", text: "Laufend und kommend", count: 1
      assert_select "h2", text: "Vergangen", count: 0
      assert_no_match "Keine Reservationen.", response.body
    end

    test "comments are escaped" do
      user = login_as_user
      create(:reservation, user: user, start: at("2026-07-01 10:00"), finish: at("2026-07-02 10:00"), comment: "<b>laut</b>")

      travel_to(at("2026-06-15 12:00")) { get account_reservations_path }

      assert_match "&lt;b&gt;laut&lt;/b&gt;", response.body
    end
  end
end
