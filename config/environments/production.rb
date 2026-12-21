# frozen_string_literal: true

require "active_support/core_ext/integer/time"

Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.action_controller.perform_caching = true
  config.require_master_key = true

  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # nginx terminates TLS and proxies to Puma over a Unix socket.
  config.assume_ssl = true
  config.force_ssl = true

  # Mail links (e.g. password reset) are built from the request host, so a
  # forged Host header must never reach the app. Integration and production
  # share this environment; each server sets its own APP_HOST.
  config.hosts = [ ENV.fetch("APP_HOST") ]

  config.log_tags = [ :request_id ]
  config.logger = ActiveSupport::TaggedLogging.logger($stdout)
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  config.cache_store = :file_store, Rails.root.join("tmp/cache")
  # rate limit, abuse and backoff counters need a store shared across workers
  config.x.security_store = ActiveSupport::Cache::FileStore.new(Rails.root.join("tmp/security_store"))

  # SMTP settings come from credentials (config/initializers/smtp.rb); the
  # link host and protocol are taken from the request at runtime
  # (ApplicationMailer#default_url_options), restricted by config.hosts.
  config.action_mailer.delivery_method = :smtp
  config.action_mailer.raise_delivery_errors = true

  config.active_support.report_deprecations = false
  config.active_record.dump_schema_after_migration = false
  config.active_record.attributes_for_inspect = [ :id ]
end
