# frozen_string_literal: true

require "test_helper"

class FormLayoutControllerSpecTest < ActionDispatch::IntegrationTest
  test "the new reservation form is a labelled grid without a table" do
    login_as_owner
    get new_reservation_path

    assert_labelled_form_grid
  end

  test "the reservation edit form is a labelled grid without a table" do
    owner = login_as_owner
    get edit_reservation_path(create(:reservation, user: owner))

    assert_labelled_form_grid
  end

  test "reservation type and comment span both grid columns on their own rows" do
    login_as_owner
    get new_reservation_path

    assert_select "form.form-grid > label.form-grid__wide[for=reservation_type_of_reservation]"
    assert_select "form.form-grid > .form-grid__wide select#reservation_type_of_reservation"
    assert_select "form.form-grid > .form-grid__wide select#reservation_is_exclusive[aria-label]"
    assert_select "form.form-grid > label.form-grid__wide[for=reservation_comment]"
    assert_select "form.form-grid > textarea.form-grid__wide#reservation_comment"
  end

  test "who, from and until are plain grid rows" do
    login_as_owner
    get new_reservation_path

    %w[reservation_user_id reservation_start reservation_finish].each do |id|
      assert_select "form.form-grid > label:not(.form-grid__wide)[for=#{id}]"
      assert_select "form.form-grid > ##{id}:not(.form-grid__wide)"
    end
  end

  test "a rejected reservation shows its errors across the whole grid" do
    owner = login_as_owner
    post reservations_path, params: { reservation: { user_id: owner.id, start: "", finish: "" } }

    assert_response :unprocessable_content
    assert_select "form.form-grid > #error_explanation.form-grid__wide"
  end

  test "invalid fields stay direct children of the grid" do
    owner = login_as_owner
    post reservations_path, params: { reservation: { user_id: owner.id, start: "", finish: "" } }

    assert_labelled_form_grid
    assert_select "form.form-grid > #reservation_finish"
  end

  test "the reservation form sets save and cancel side by side, cancel as a button" do
    login_as_owner
    get new_reservation_path

    assert_select "form.form-grid > .form-grid__actions" do
      assert_select "input[type=submit].submit[value=Speichern]"
      assert_select "a.button-secondary", text: "Abbrechen"
    end
  end

  test "reservation labels carry no colon" do
    login_as_owner
    get new_reservation_path

    assert_labels_without_colon
  end

  private

  def assert_labelled_form_grid
    assert_select "table", count: 0
    assert_select "form.form-grid"

    visible_fields.each do |field|
      assert_predicate field.ancestors("form.form-grid"), :any?, "#{field['name']} lies outside the form grid"
      assert labelled?(field), "#{field['name']} has neither a label nor an aria-label"
    end
    assert_select "form.form-grid input[type=submit]:not(.submit)", count: 0
  end

  def assert_labels_without_colon
    css_select("form.form-grid label").each do |label|
      assert_no_match(/:\s*\z/, label.text, "label “#{label.text}” ends with a colon")
    end
  end

  def visible_fields
    css_select("form input, form select, form textarea").reject do |field|
      field["type"].in?(%w[hidden submit button]) || field.has_attribute?("hidden") ||
        field.ancestors("[aria-hidden=true]").any?
    end
  end

  def labelled?(field)
    return true if field["aria-label"].present?

    field["id"].present? && css_select("form.form-grid > label[for='#{field['id']}']").any?
  end
end

#   test "the password reset request form is a labelled grid without a table" do
#     get new_password_reset_path
#
#     assert_labelled_form_grid
#     assert_labels_without_colon
#   end
#
#   test "the password reset request sets send and back to login side by side" do
#     get new_password_reset_path
#
#     assert_select "form.form-grid > .form-grid__actions" do
#       assert_select "input[type=submit].submit[value='Link senden']"
#       assert_select "a.button-secondary[href=?]", new_session_path, text: "Zurück zum Login"
#     end
#   end
#
#   test "the new password form after a reset is a labelled grid with the passphrase hint in the field column" do
#     get edit_password_reset_path(token: create(:user).password_reset_token)
#
#     assert_labelled_form_grid
#     assert_labels_without_colon
#     assert_select "form.form-grid > .form-grid__hint .passphrase-hint"
#   end
#
#   test "the password change form is a labelled grid with the passphrase hint in the field column" do
#     login_as_user
#     get edit_password_path
#
#     assert_labelled_form_grid
#     assert_labels_without_colon
#     assert_select "form.form-grid > .form-grid__hint .passphrase-hint"
#   end
#
#   test "the own account form is a labelled grid without a table" do
#     login_as_user
#     get account_path
#
#     assert_labelled_form_grid
#     assert_labels_without_colon
#   end
#
#   test "the new user form is a labelled grid with the passphrase hint in the field column" do
#     login_as_owner
#     get new_user_path
#
#     assert_labelled_form_grid
#     assert_labels_without_colon
#     assert_select "form.form-grid > .form-grid__hint .passphrase-hint"
#   end
#
#   test "the user edit form is a labelled grid with the passphrase hint in the field column" do
#     login_as_owner
#     get edit_user_path(create(:user, name: "Edited", email: "edited@example.com"))
#
#     assert_labelled_form_grid
#     assert_labels_without_colon
#     assert_select "form.form-grid > .form-grid__hint .passphrase-hint"
#   end
#
#   test "the login form is a labelled grid without a table" do
#     get new_session_path
#
#     assert_labelled_form_grid
#     assert_labels_without_colon
#   end
#
#   test "the login form sets login and the passkey button side by side" do
#     get new_session_path
#
#     assert_select "form.form-grid > .form-grid__actions" do
#       assert_select "input[type=submit].submit[value=Login]"
#       assert_select "button[type=button][hidden].button-secondary", text: "Mit Passkey anmelden"
#     end
#   end
#
#   test "forgotten password stays a text link below the login form" do
#     get new_session_path
#
#     assert_select "form.form-grid a", count: 0
#     assert_select "a:not(.button-secondary)[href=?]", new_password_reset_path, text: "Passwort vergessen?"
#   end
