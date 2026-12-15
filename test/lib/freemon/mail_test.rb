# frozen_string_literal: true

require "test_helper"

# The one switch for everything that needs mail, and what production makes of
# the SMTP_* variables. The settings are read at boot, so those tests boot the
# app in a subprocess (slow, like the launcher's).
class Freemon::MailTest < ActiveSupport::TestCase
  teardown do
    Rails.configuration.x.personal = false
    Rails.configuration.x.demo = false
    Rails.configuration.x.open_signup = true
  end

  test "mail is on for a hosted instance that was given a server, and never for the other modes" do
    assert_not Freemon::Mail.enabled?

    turn_mail_on
    assert Freemon::Mail.enabled?

    Rails.configuration.x.demo = true
    assert_not Freemon::Mail.enabled?
    Rails.configuration.x.personal = true
    assert_not Freemon::Mail.enabled?
  end

  test "the boot warning is for open sign-up without mail, and nothing else" do
    assert_match "anyone can register with any email address", Freemon::Mail.open_signup_warning

    turn_mail_on
    assert_nil Freemon::Mail.open_signup_warning

    Rails.configuration.x.mail = false
    Rails.configuration.x.open_signup = false
    assert_nil Freemon::Mail.open_signup_warning

    Rails.configuration.x.open_signup = true
    Rails.configuration.x.personal = true
    assert_nil Freemon::Mail.open_signup_warning
  end

  SETTINGS = <<~RUBY
    mailer = ActionMailer::Base
    print({ enabled: Freemon::Mail.enabled?, deliveries: mailer.perform_deliveries, method: mailer.delivery_method,
            smtp: mailer.smtp_settings, host: mailer.default_url_options[:host], from: ApplicationMailer.default[:from].call }.to_json)
  RUBY
  SERVER = { "SMTP_ADDRESS" => "smtp.example.net", "SMTP_USERNAME" => "freemon", "SMTP_PASSWORD" => "secret",
             "APP_HOST" => "books.example.net", "MAILER_FROM" => "Freemon <books@example.net>" }.freeze

  test "production without SMTP_ADDRESS delivers nothing" do
    settings = production({})

    assert_equal false, settings["enabled"]
    assert_equal false, settings["deliveries"]
  end

  test "production with SMTP_ADDRESS sends through it, over implicit TLS on the default port 465" do
    settings = production(SERVER)

    assert_equal true, settings["enabled"]
    assert_equal true, settings["deliveries"]
    assert_equal "smtp", settings["method"]
    assert_equal({ "address" => "smtp.example.net", "port" => 465, "user_name" => "freemon", "password" => "secret",
                   "authentication" => "plain", "tls" => true }, settings["smtp"].except("open_timeout", "read_timeout"))
    assert_equal "books.example.net", settings["host"]
    assert_equal "Freemon <books@example.net>", settings["from"]
  end

  test "any other port must upgrade with STARTTLS, and never falls back to clear text" do
    smtp = production(SERVER.merge("SMTP_PORT" => "587"))["smtp"]

    assert_equal 587, smtp["port"]
    assert_equal true, smtp["enable_starttls"]
    assert_not smtp.key?("tls")
    assert_not smtp.key?("enable_starttls_auto")
  end

  test "a server that needs no sign-in is given none" do
    smtp = production(SERVER.merge("SMTP_USERNAME" => nil, "SMTP_PASSWORD" => nil, "SMTP_PORT" => "25"))["smtp"]

    assert_equal({ "address" => "smtp.example.net", "port" => 25, "enable_starttls" => true }, smtp.except("open_timeout", "read_timeout"))
  end

  test "the personal instance and the demo send nothing even with SMTP_ADDRESS set" do
    [ { "FREEMON_HOST" => "freemon.localhost" }, { "DEMO_MODE" => "1" } ].each do |mode|
      settings = production(SERVER.merge(mode))

      assert_equal false, settings["enabled"], mode.inspect
      assert_equal false, settings["deliveries"], mode.inspect
    end
  end

  test "mail without the host of its links or a From address doesn't start" do
    output = boot(SERVER.merge("APP_HOST" => nil, "MAILER_FROM" => nil), "print 1")

    assert_match "SMTP_ADDRESS is set, so mail is on, but APP_HOST and MAILER_FROM must be set too", output
  end

  test "production warns once at boot about open sign-up without mail, and says nothing otherwise" do
    warning = "anyone can register with any email address"

    assert_equal 1, boot({ "OPEN_SIGNUP" => "1" }, "print 1").scan(warning).size
    assert_no_match warning, boot({}, "print 1")
    assert_no_match warning, boot(SERVER.merge("OPEN_SIGNUP" => "1"), "print 1")
    assert_no_match warning, boot({ "OPEN_SIGNUP" => "1", "FREEMON_HOST" => "freemon.localhost" }, "print 1")
  end

  private

  def production(env) = JSON.parse(boot(env, SETTINGS)[/\{.*\}/m])

  # Standard output and the log (production logs to STDOUT) together.
  def boot(env, script)
    cleared = %w[SMTP_ADDRESS SMTP_PORT SMTP_USERNAME SMTP_PASSWORD APP_HOST MAILER_FROM OPEN_SIGNUP FREEMON_HOST DEMO_MODE].to_h { |name| [ name, nil ] }
    env = cleared.merge("RAILS_ENV" => "production", "SECRET_KEY_BASE" => "x" * 64, "RAILS_LOG_LEVEL" => "warn").merge(env)
    IO.popen(env, [ "bin/rails", "runner", script ], chdir: Rails.root.to_s, err: [ :child, :out ], &:read)
  end
end
