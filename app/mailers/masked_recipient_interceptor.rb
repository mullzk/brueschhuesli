# frozen_string_literal: true

class MaskedRecipientInterceptor
  class InvalidRecipient < StandardError; end

  HTML_BODY_START = /\A(?:.*?<body[^>]*>)?/mi

  class << self
    def masked_recipient
      address = ENV["MAIL_MASKED_RECIPIENT"].to_s.strip
      return if address.empty?
      return address if address.match?(URI::MailTo::EMAIL_REGEXP)

      raise InvalidRecipient, "MAIL_MASKED_RECIPIENT is not a valid email address: #{address.inspect}"
    end

    def delivering_email(message)
      recipient = masked_recipient
      return unless recipient

      prepend_original_recipients(message)
      message.to = recipient
      message.cc = nil
      message.bcc = nil
    end

    private

    def prepend_original_recipients(message)
      lines = original_recipient_lines(message)
      text_parts_of(message).each do |part|
        part.body = content_with_notice(part, lines)
      end
    end

    def content_with_notice(part, lines)
      return html_with_notice(part.decoded, lines) if part.mime_type == "text/html"

      text_with_notice(part.decoded, lines)
    end

    def original_recipient_lines(message)
      { "To" => message.to, "Cc" => message.cc, "Bcc" => message.bcc }.filter_map do |field, addresses|
        "#{field}: #{Array(addresses).join(', ')}" if addresses.present?
      end
    end

    def text_parts_of(message)
      message.multipart? ? [ message.text_part, message.html_part ].compact : [ message ]
    end

    def text_with_notice(text, lines)
      "#{lines.join("\n")}\n\n#{text}"
    end

    def html_with_notice(html, lines)
      notice = "<p>#{lines.map { |line| ERB::Util.html_escape(line) }.join('<br>')}</p>"
      html.sub(HTML_BODY_START) { |start| "#{start}#{notice}" }
    end
  end
end
