require "test_helper"
require "capybara/selenium/driver"

# Capybara 3.40.0 ends ChromeDriver#reset! with the CDP call
# Storage.clearDataForOrigin(origin: "*"), which Chrome 158 rejects with
# "invalid argument: * is not a valid URL"; cookies are already cleared by
# then. Only that call with that origin is silenced. Drop this patch once a
# Capybara release stops sending the wildcard origin.
module CapybaraChromeWildcardOriginPatch
  private

  def execute_cdp(cmd, params = {})
    super
  rescue Selenium::WebDriver::Error::InvalidArgumentError
    raise unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(CapybaraChromeWildcardOriginPatch)

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1100, 900 ]
end
