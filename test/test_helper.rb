# frozen_string_literal: true

# SimpleCov must start before any application code is required so that every
# loaded line is tracked. Keep this block at the very top of the file.
require "simplecov"
SimpleCov.start "rails" do
  enable_coverage :branch
  skip "/test/"
  skip "/config/"
end

ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require "mocha/minitest"

class ActiveSupport::TestCase
  # Use FactoryBot's short syntax (create/build/...) without the FactoryBot prefix.
  include FactoryBot::Syntax::Methods

  # Time-dependent behaviour is exercised via travel_to/freeze_time from
  # ActiveSupport::Testing::TimeHelpers (already mixed into this base class).

  # takes at("2010-02-01") or at("2010-02-01 14:30")
  def at(iso_formatted_date_or_datetime)
    DateTime.parse(iso_formatted_date_or_datetime)
  end

  # takes on("2010-02-01") for a whole calendar day (a Date, not an instant)
  def on(iso_formatted_date)
    Date.parse(iso_formatted_date)
  end

  # CI has no master key, so every test that sends a mail needs these stubbed.
  def stub_smtp_credentials(from: "admin@example.com", production_host: "prod.example")
    smtp = Struct.new(:from, :production_host, keyword_init: true).new(from: from, production_host: production_host)
    Rails.application.credentials.stubs(:smtp).returns(smtp)
  end
end

class ActionDispatch::IntegrationTest
  # Every login counts toward the address rate limit, which would otherwise
  # pile up across the whole suite and start rejecting logins.
  setup { Rails.configuration.x.security_store.clear }

  # Creates a user and signs it in through the real login flow. Returns the
  # user. Defaults to a member; tests that need elevated rights call
  # login_as_owner.
  def login_as_user(name: "Session User", email: "session-user@example.com", password: "correct horse battery", role: :member)
    user = create(:user, name: name, email: email, password: password, role: role)
    post session_path, params: { name: name, password: password }
    user
  end

  def login_as_owner(**)
    login_as_user(role: :owner, **)
  end
end
