# frozen_string_literal: true

class AbuseMonitor
  THRESHOLD = 5
  WINDOW = 1.hour
  COOLDOWN = 1.hour
  MAX_INCIDENTS = 20

  REASONS = {
    honeypot: "Verstecktes Formularfeld ausgefüllt",
    invalid_stamp: "Formularstempel fehlt oder ist ungültig",
    submitted_too_fast: "Formular zu schnell abgeschickt",
    address_rate_limit: "Rate-Limit pro IP-Adresse überschritten",
    account_rate_limit: "Rate-Limit pro Konto überschritten"
  }.freeze

  Incident = Data.define(:at, :reason, :ip, :user_name) do
    def reason_description = REASONS.fetch(reason)
  end

  COUNT_KEY = "password_reset_abuse:count"
  INCIDENTS_KEY = "password_reset_abuse:incidents"
  COOLDOWN_KEY = "password_reset_abuse:alerted"

  def initialize(store: Rails.configuration.x.security_store)
    @store = store
  end

  def record(reason:, ip:, user:)
    count = @store.increment(COUNT_KEY, 1, expires_in: WINDOW)
    remember(Incident.new(at: Time.current, reason: reason, ip: ip, user_name: user.name), new_window: count == 1)
    alert_admin(count) if count >= THRESHOLD
  end

  private

  def remember(incident, new_window:)
    earlier = new_window ? [] : incidents
    @store.write(INCIDENTS_KEY, (earlier + [ incident ]).last(MAX_INCIDENTS), expires_in: WINDOW)
  end

  def incidents
    @store.read(INCIDENTS_KEY) || []
  end

  def alert_admin(count)
    return unless Rails.application.credentials.smtp
    return unless @store.write(COOLDOWN_KEY, true, expires_in: COOLDOWN, unless_exist: true)

    AdminMailer.abuse_alert(count: count, incidents: incidents).deliver_now
  end
end
