# frozen_string_literal: true

require "application_system_test_case"

class FormLayoutSystemSpecTest < ApplicationSystemTestCase
  test "who, from and until line up in one field column" do
    open_new_reservation_form

    lefts = %w[reservation_user_id reservation_start reservation_finish].map { |id| rect("##{id}")[:left] }

    assert_equal 1, lefts.uniq.size, "field columns start at #{lefts.inspect}"
    assert_operator lefts.first, :>, rect("label[for=reservation_user_id]")[:right]
  end

  test "the comment spans both grid columns below its own label" do
    open_new_reservation_form

    comment = rect("#reservation_comment")

    assert_equal rect("label[for=reservation_user_id]")[:left], comment[:left]
    assert_operator comment[:right], :>=, rect("#reservation_user_id")[:right]
    assert_operator comment[:top], :>=, rect("label[for=reservation_comment]")[:bottom]
  end

  test "save and cancel stand side by side" do
    open_new_reservation_form

    assert_side_by_side "input[type=submit][value=Speichern]", "a.button-secondary"
  end

  test "the reservation buttons line up with the field column" do
    open_new_reservation_form

    assert_equal rect("#reservation_user_id")[:left], rect("input[type=submit][value=Speichern]")[:left]
  end

  test "on a phone the label sits above its field" do
    resize_to(:mobile)
    open_new_reservation_form

    label = rect("label[for=reservation_user_id]")
    field = rect("#reservation_user_id")

    assert_operator field[:top], :>=, label[:bottom]
    assert_equal label[:left], field[:left]
  end

  test "login and the passkey button stand side by side" do
    visit new_session_path

    assert_button "Mit Passkey anmelden"

    assert_side_by_side "input[type=submit][value=Login]", "button.button-secondary"
  end

  test "the login buttons line up with the field column" do
    visit new_session_path

    assert_equal rect("#name")[:left], rect("input[type=submit][value=Login]")[:left]
  end

  test "on a phone login and the passkey button still stand side by side" do
    resize_to(:mobile)
    visit new_session_path

    assert_button "Mit Passkey anmelden"

    assert_side_by_side "input[type=submit][value=Login]", "button.button-secondary"
  end

  private

  def open_new_reservation_form
    sign_in_as.update!(role: :owner)
    visit new_reservation_path

    assert_selector "form.form-grid"
  end

  def rect(selector)
    box = evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().toJSON()")
    box.slice("left", "right", "top", "bottom").transform_keys(&:to_sym).transform_values(&:round)
  end

  def assert_side_by_side(first_selector, second_selector)
    first = rect(first_selector)
    second = rect(second_selector)

    assert_in_delta (first[:top] + first[:bottom]) / 2.0, (second[:top] + second[:bottom]) / 2.0, 2
    assert_operator second[:left], :>, first[:right]
  end
end
