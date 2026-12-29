# frozen_string_literal: true

require "test_helper"

class AbrechnungHelperTest < ActionView::TestCase
  include ApplicationHelper

  test "excel_hours_format reserves the space of missing decimals" do
    assert_equal "0_._0_0", excel_hours_format(8.hours.to_f)
    assert_equal "0.0_0", excel_hours_format(8.5.hours.to_f)
    assert_equal "0.00", excel_hours_format(8.hours.to_f + 20.minutes)
  end

  test "excel_hours_format handles the total of an empty report" do
    assert_equal "0_._0_0", excel_hours_format(0)
  end
end
