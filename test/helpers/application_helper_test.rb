# frozen_string_literal: true

require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  test "duration_tag drops trailing zeros" do
    assert_equal "10h", text_of(duration_tag(10.hours.to_f))
    assert_equal "0.5h", text_of(duration_tag(30.minutes.to_f))
    assert_equal "0h", text_of(duration_tag(0))
  end

  test "duration_tag carries a rounded-up hour over to the day" do
    assert_equal "1d 00h", text_of(duration_tag(1.day.to_f - 1))
  end

  private

  def text_of(html)
    Nokogiri::HTML5.fragment(html).text
  end
end
