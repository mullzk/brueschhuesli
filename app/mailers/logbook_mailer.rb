# frozen_string_literal: true

class LogbookMailer < ApplicationMailer
  def new_entry(entry, recipient:)
    @entry = entry
    @recipient = recipient

    mail(to: recipient.email, subject: "Neuer Eintrag im Logbuch – Brüschhüsli")
  end
end
