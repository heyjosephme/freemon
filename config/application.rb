require_relative "boot"

# Every part of Rails the app uses. Action Mailbox and Action Text are left
# out: nothing uses them, and Action Mailbox draws public routes of its own.
require "rails"
%w[
  active_record/railtie
  active_storage/engine
  action_controller/railtie
  action_view/railtie
  action_mailer/railtie
  active_job/railtie
  action_cable/engine
  rails/test_unit/railtie
].each { |railtie| require railtie }

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Freemon
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # Japan-only app: "today" (and so the current fiscal year) follows JST.
    config.time_zone = "Tokyo"

    # The interface speaks one language at a time (config/locales/<locale>/,
    # one file per area of the app). Japanese is what everything that isn't the
    # interface is written in: PDFs, journal descriptions, sample data.
    config.i18n.default_locale = :ja
    config.i18n.available_locales = [ :ja, :en, :"zh-CN" ]
    config.i18n.load_path += Dir[Rails.root.join("config/locales/**/*.yml")]

    # How this instance runs (lib/freemon/mode.rb): personal when bin/freemon
    # started it (only the launcher sets FREEMON_HOST), the public demo with
    # DEMO_MODE, and otherwise hosted, where people sign in.
    config.x.personal = ENV["FREEMON_HOST"].present?
    # The public demo (lib/freemon/demo.rb): sample data only, reset every night.
    # Never together with bin/freemon, which holds real books.
    config.x.demo = ENV["DEMO_MODE"].present? && !config.x.personal
    # Whether anyone may make themselves an account on a hosted instance
    # (OPEN_SIGNUP=1). Closed unless said otherwise in production, where users
    # are then added with `bin/rails users:create`; open in development and test.
    config.x.open_signup = ActiveModel::Type::Boolean.new.cast(ENV.fetch("OPEN_SIGNUP") { Rails.env.local? }) == true
    # Uploaded files are served by the app's own controllers, to the owner of
    # the book they belong to (ServesStoredFiles). Active Storage's routes hand
    # a file to anyone holding its signed URL and take uploads from anyone, so
    # they are never drawn.
    config.active_storage.draw_routes = false
    # Where this instance's source code is (AGPL-3.0 section 13: a modified
    # version served over a network must offer its users the source). The
    # sidebar links to it; set SOURCE_URL when you run a fork.
    config.x.source_url = ENV.fetch("SOURCE_URL", "https://github.com/heyjosephme/freemon")
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
