# frozen_string_literal: true

require "application_system_test_case"

class TariffSystemSpecTest < ApplicationSystemTestCase
  test "whole hours line up whether or not a duration has decimals" do
    user = sign_in_as
    create(:reservation, user: user, start: at("2026-07-01 12:00"), finish: at("2026-07-01 20:00"))
    create(:reservation, user: user, start: at("2026-07-02 12:00"), finish: at("2026-07-02 20:30"))
    create(:reservation, user: user, start: at("2026-07-03 12:00"), finish: at("2026-07-03 20:20"))

    visit abrechnung_benutzer_path(id: user.id, year: 2026)

    assert_selector ".nutzungen .duration__tail", count: 4
    assert_equal 1, tail_positions.uniq.size, "whole hours end at #{tail_positions.inspect}"
  end

  private

  def tail_positions
    evaluate_script("[...document.querySelectorAll('.nutzungen .duration__tail')].map(tail => tail.getBoundingClientRect().left)")
      .map(&:round)
  end
end
