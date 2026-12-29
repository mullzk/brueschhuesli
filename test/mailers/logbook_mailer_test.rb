# frozen_string_literal: true

require "test_helper"

class LogbookMailerTest < ActionMailer::TestCase
  setup do
    stub_smtp_credentials
    Current.request_host = "huesli.example"
    Current.request_protocol = "https://"
  end

  test "the link leads to the host the entry was written on" do
    mail = new_entry_mail(build(:log_entry))

    [ mail.text_part, mail.html_part ].each do |part|
      assert_includes part.decoded, "https://huesli.example/logbuch"
    end
  end

  test "the text part shows special characters as they were written" do
    mail = new_entry_mail(build(:log_entry, text: "Tee & Honig < 1 Glas", author_name: "Vera & Peppo"))

    assert_includes mail.text_part.decoded, "Tee & Honig < 1 Glas"
    assert_includes mail.text_part.decoded, "Vera & Peppo"
  end

  private

  def new_entry_mail(entry)
    LogbookMailer.new_entry(entry, recipient: build(:user))
  end
end
