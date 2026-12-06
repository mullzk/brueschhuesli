# frozen_string_literal: true

# Spec-Tests — Vorhaben 5, Mailer-Schicht.
# Aktiviert schrittweise: Reset-Mail inkl. Link-Verdrahtung aus #2 §4
# (§3, Schritt 4). Die SMTP-Credentials sind gestubbt (CI hat keinen
# Master-Key).

require "test_helper"

class LoginUserMailerSpecTest < ActionMailer::TestCase
  STUB_FROM = "from@example.com"

  setup do
    stub_smtp_credentials
    Current.request_host = "reservation.example"
    Current.request_protocol = "https://"
  end

  # --- Schritt 4: PasswordsMailer#reset (§3) --------------------------------

  test "the reset mail goes to the user from the configured sender" do
    user = create(:user, email: "anna@example.com")
    mail = PasswordsMailer.reset(user)

    assert_equal [ "anna@example.com" ], mail.to
    assert_equal [ STUB_FROM ], mail.from
    assert_equal "Passwort zurücksetzen – Brüschhüsli", mail.subject
  end

  test "the reset mail greets the user by name in both parts" do
    mail = PasswordsMailer.reset(create(:user, name: "Anna Muster"))

    assert_includes text_body(mail), "Anna Muster"
    assert_includes html_body(mail), "Anna Muster"
  end

  test "the reset link carries a token that resolves to the user" do
    user = create(:user)
    link = reset_link(PasswordsMailer.reset(user))

    assert_equal user, User.find_by_password_reset_token!(token_from(link))
  end

  test "the reset link points to the reset form on the requesting host and protocol" do
    link = URI(reset_link(PasswordsMailer.reset(create(:user))))

    assert_equal "https", link.scheme
    assert_equal "reservation.example", link.host
    assert_equal "/password_reset/edit", link.path
  end

  test "the reset link follows a plain-http request on a port" do
    Current.request_host = "localhost:3000"
    Current.request_protocol = "http://"
    link = URI(reset_link(PasswordsMailer.reset(create(:user))))

    assert_equal "http", link.scheme
    assert_equal "localhost", link.host
    assert_equal 3000, link.port
  end

  test "the html part links to the same reset url as the text part" do
    mail = PasswordsMailer.reset(create(:user))

    assert_includes html_body(mail), %(href="#{reset_link(mail)}")
  end

  test "the reset mail states how long the link stays valid" do
    mail = PasswordsMailer.reset(create(:user))

    assert_includes text_body(mail), "15 Minuten"
    assert_includes html_body(mail), "15 Minuten"
  end

  test "the reset mail tells an unsuspecting recipient to ignore it" do
    mail = PasswordsMailer.reset(create(:user))

    assert_includes text_body(mail), "kannst du diese Mail ignorieren"
    assert_includes html_body(mail), "kannst du diese Mail ignorieren"
  end

  private

  def text_body(mail)
    mail.text_part.body.decoded
  end

  def html_body(mail)
    mail.html_part.body.decoded
  end

  def reset_link(mail)
    text_body(mail)[%r{https?://\S+}]
  end

  def token_from(link)
    Rack::Utils.parse_query(URI(link).query).fetch("token")
  end

  def stub_smtp_credentials
    smtp = Struct.new(:from, :production_host, keyword_init: true)
                 .new(from: STUB_FROM, production_host: "prod.example")
    Rails.application.credentials.stubs(:smtp).returns(smtp)
  end
end
