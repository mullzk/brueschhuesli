# frozen_string_literal: true

class LoginThrottle
  INITIAL_BACKOFF = 0.05
  GROWTH = 1.1
  MAX_BACKOFF = 60.seconds
  EXPIRY = 1.day

  Failures = Data.define(:count, :last_at) do
    def retry_at = last_at + LoginThrottle.backoff(count)
  end

  def self.backoff(failure_count)
    [ (INITIAL_BACKOFF * (GROWTH**failure_count)).seconds, MAX_BACKOFF ].min
  end

  def initialize(user, store: Rails.configuration.x.security_store)
    @key = "login_throttle:user:#{user.id}"
    @store = store
  end

  def blocked?
    failures = @store.read(@key)
    failures.present? && Time.current < failures.retry_at
  end

  def record_failure
    count = (@store.read(@key)&.count || 0) + 1
    @store.write(@key, Failures.new(count: count, last_at: Time.current), expires_in: EXPIRY)
  end

  def reset
    @store.delete(@key)
  end
end
