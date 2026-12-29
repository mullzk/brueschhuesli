# frozen_string_literal: true

require "test_helper"

class MaskedRecipientInterceptorTest < ActionMailer::TestCase
  MASKED_RECIPIENT = "tester@example.com"

  class SampleMailer < ApplicationMailer
    def multipart
      mail(to: "max@example.com", cc: "cc@example.com", bcc: "bcc@example.com", subject: "Hallo") do |format|
        format.text { render plain: "Grüsse aus dem Hüsli" }
        format.html { render html: "<html><body class=\"mail\"><p>Grüsse aus dem Hüsli</p></body></html>".html_safe }
      end
    end

    def text_only
      mail(to: "max@example.com", subject: "Hallo") { |format| format.text { render plain: "Grüsse" } }
    end

    def html_only
      mail(to: "max@example.com", subject: "Hallo") { |format| format.html { render html: "<p>Grüsse</p>".html_safe } }
    end
  end

  setup do
    stub_smtp_credentials
    @original_masked_recipient = ENV.fetch("MAIL_MASKED_RECIPIENT", nil)
  end

  teardown { ENV["MAIL_MASKED_RECIPIENT"] = @original_masked_recipient }

  test "mails are redirected to the masked recipient only" do
    mail = deliver_masked(:multipart)

    assert_equal [ MASKED_RECIPIENT ], mail.destinations
    assert_nil mail.cc
    assert_nil mail.bcc
  end

  test "the original recipients precede the content of both body parts" do
    mail = received(deliver_masked(:multipart))

    [ mail.text_part, mail.html_part ].each do |part|
      assert_match(/To: max@example.com.*Cc: cc@example.com.*Bcc: bcc@example.com.*Grüsse aus dem Hüsli/m, part.decoded)
    end
  end

  test "the notice is placed inside the html body" do
    html = received(deliver_masked(:multipart)).html_part.decoded

    assert_match(/\A<html><body class="mail"><p>.*To: max@example.com/m, html)
  end

  test "address fields that were not set are left out of the notice" do
    text = received(deliver_masked(:text_only)).decoded

    assert_includes text, "To: max@example.com"
    assert_no_match(/cc:/i, text)
  end

  test "single-part mails keep their content type and get the notice" do
    text_mail = received(deliver_masked(:text_only))
    html_mail = received(deliver_masked(:html_only))

    assert_equal "text/plain", text_mail.mime_type
    assert_match(/To: max@example.com.*Grüsse/m, text_mail.decoded)
    assert_equal "text/html", html_mail.mime_type
    assert_match(%r{<p>.*To: max@example.com.*</p>.*<p>Grüsse</p>}m, html_mail.decoded)
  end

  test "recipients are escaped in the html part" do
    ENV["MAIL_MASKED_RECIPIENT"] = MASKED_RECIPIENT
    message = Mail.new(to: "\"<b>max</b>\"@example.com", content_type: "text/html; charset=UTF-8", body: "<p>Hallo</p>")
    MaskedRecipientInterceptor.delivering_email(message)

    assert_not_includes message.decoded, "<b>max</b>"
    assert_includes message.decoded, "&lt;b&gt;max&lt;/b&gt;"
  end

  test "mails stay untouched when the variable is missing or blank" do
    [ nil, "", "  " ].each do |value|
      mail = deliver_with(value, :multipart)

      assert_equal [ "max@example.com" ], mail.to
      assert_equal [ "cc@example.com" ], mail.cc
      assert_equal [ "bcc@example.com" ], mail.bcc
      assert_not_includes mail.text_part.decoded, "max@example.com"
    end
  end

  test "an invalid address raises instead of mailing the real recipients" do
    assert_no_emails do
      assert_raises(MaskedRecipientInterceptor::InvalidRecipient) { deliver_with("tester.example.com", :multipart) }
    end
  end

  private

  def deliver_masked(action)
    deliver_with(MASKED_RECIPIENT, action)
  end

  def deliver_with(masked_recipient, action)
    ENV["MAIL_MASKED_RECIPIENT"] = masked_recipient
    SampleMailer.public_send(action).deliver_now
  end

  def received(mail)
    Mail.new(mail.encoded)
  end
end
