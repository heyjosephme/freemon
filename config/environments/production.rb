require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :local

  # Assume all access to the app is happening through a SSL-terminating reverse proxy.
  # config.assume_ssl = true

  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  # config.force_ssl = true

  # Skip http-to-https redirect for the default health check endpoint.
  # config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # bin/freemon runs this environment as a private instance on your machine.
  # Only its hostname is accepted, which blocks DNS rebinding against an app
  # with no login; traffic is HTTPS-only; and assets are served live instead
  # of being precompiled into the repo, where they'd shadow development's.
  if config.x.personal
    config.hosts = [ ENV["FREEMON_HOST"] ]
    config.force_ssl = true
    config.assets.server = true
  else
    # A hosted instance and the public demo sit behind a proxy that terminates
    # TLS (Kamal's). Session cookies are only ever sent over HTTPS.
    config.assume_ssl = true
    config.force_ssl = true
  end

  # Log to STDOUT with the current request id as a default log tag.
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Replace the default in-process memory cache store with a durable alternative.
  config.cache_store = :solid_cache_store

  # Replace the default in-process and non-durable queuing backend for Active Job.
  config.active_job.queue_adapter = :solid_queue
  config.solid_queue.connects_to = { database: { writing: :queue } }

  # Mail is sent only when SMTP_ADDRESS is set (config.x.mail, which is what
  # Freemon::Mail.enabled? reads); without it nothing is delivered and the app
  # asks for nothing that needs mail. Plain SMTP, whoever provides it:
  #
  #   SMTP_ADDRESS, SMTP_PORT (465), SMTP_USERNAME, SMTP_PASSWORD
  #   APP_HOST     the public hostname, for the links in the mail
  #   MAILER_FROM  the From address (ApplicationMailer)
  #
  # Port 465 is TLS from the first byte. Any other port must upgrade with
  # STARTTLS before anything is sent: enable_starttls, never the _auto variant,
  # which carries on in clear when the server doesn't offer it. Delivery errors
  # are raised, so a mail that couldn't be sent fails its job instead of
  # vanishing.
  config.action_mailer.perform_deliveries = config.x.mail
  if config.x.mail
    missing = %w[APP_HOST MAILER_FROM].reject { |name| ENV[name].present? }
    raise "SMTP_ADDRESS is set, so mail is on, but #{missing.join(" and ")} must be set too: the links in a mail and its From address come from them." if missing.any?

    smtp_port = ENV.fetch("SMTP_PORT", 465).to_i
    config.action_mailer.delivery_method = :smtp
    config.action_mailer.raise_delivery_errors = true
    config.action_mailer.smtp_settings = {
      address: ENV["SMTP_ADDRESS"],
      port: smtp_port,
      user_name: ENV["SMTP_USERNAME"].presence,
      password: ENV["SMTP_PASSWORD"].presence,
      authentication: (:plain if ENV["SMTP_USERNAME"].present?)
    }.compact.merge(smtp_port == 465 ? { tls: true } : { enable_starttls: true })
  end

  # The host of the links in mail: APP_HOST, the public hostname of a hosted instance.
  config.action_mailer.default_url_options = { host: ENV.fetch("APP_HOST", "example.com"), protocol: "https" }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # Enable DNS rebinding protection and other `Host` header attacks.
  # config.hosts = [
  #   "example.com",     # Allow requests from example.com
  #   /.*\.example\.com/ # Allow requests from subdomains like `www.example.com`
  # ]
  #
  # Skip DNS rebinding protection for the default health check endpoint.
  # config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
end
