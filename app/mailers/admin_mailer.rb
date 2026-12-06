# frozen_string_literal: true

class AdminMailer < ApplicationMailer
  def abuse_alert(count:, incidents:)
    @count = count
    @incidents = incidents
    @since = incidents.first&.at
    @cooldown_minutes = AbuseMonitor::COOLDOWN.in_minutes.to_i

    mail(to: Rails.application.credentials.smtp.from, subject: "Verdächtige Passwort-Reset-Anfragen – Brüschhüsli")
  end
end
