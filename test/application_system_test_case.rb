# frozen_string_literal: true

require "test_helper"
require "capybara/selenium/driver_specializations/chrome_driver"

# Chrome 158 rejects the "*" origin that Capybara 3.40 (the latest release) sends
# to Storage.clearDataForOrigin when it resets a session, which failed every test
# that ran after the first Chrome one. Clear the cookies of every origin and the
# app's own storage instead. Drop this once Capybara stops sending "*".
module ChromeStorageResetFix
  private

  def execute_cdp(cmd, params = {})
    return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

    super("Network.clearBrowserCookies")
    origin = Capybara.current_session.server&.base_url
    super(cmd, params.merge(origin: origin)) if origin
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ChromeStorageResetFix)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # The suite runs in Japanese: a browser that asks for Japanese, as the
  # pages before signing in follow Accept-Language.
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ] do |options|
    options.add_argument("--accept-lang=ja")
    options.add_preference("intl.accept_languages", "ja")
  end
end
