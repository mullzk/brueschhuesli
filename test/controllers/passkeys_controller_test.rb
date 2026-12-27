# frozen_string_literal: true

require "test_helper"

class PasskeysControllerTest < ActionDispatch::IntegrationTest
  test "a user without passkeys sees an empty list" do
    login_as_user

    get passkeys_path

    assert_response :success
    assert_select ".passkey-list__item", count: 0
    assert_select "p", text: "Es ist noch kein Passkey gespeichert."
  end

  test "a rejected rename explains the problem and keeps showing the saved nickname" do
    user = login_as_user
    passkey = create(:passkey, user: user, nickname: "Mac")

    patch passkey_path(passkey), params: { passkey: { nickname: "" } }

    assert_select "#error_explanation li", text: "Name muss ausgefüllt werden"
    assert_select "input[name=?][value=?]", "passkey[nickname]", "Mac"
  end

  test "a nickname with markup is escaped" do
    user = login_as_user
    create(:passkey, user: user, nickname: "<script>alert(1)</script>")

    get passkeys_path

    assert_no_match "<script>alert(1)", response.body
  end
end
