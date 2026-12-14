# frozen_string_literal: true

require "test_helper"

# The three ways an instance runs (Freemon::Mode).
class ModesTest < ActionDispatch::IntegrationTest
  teardown do
    Rails.configuration.x.personal = false
    Rails.configuration.x.demo = false
  end

  test "an instance is hosted unless something says otherwise" do
    assert_equal :hosted, Freemon::Mode.name
    assert Freemon::Mode.hosted?
  end

  test "bin/freemon's instance is personal, even if DEMO_MODE were set as well" do
    Rails.configuration.x.personal = true
    Rails.configuration.x.demo = true

    assert_equal :personal, Freemon::Mode.name
    assert_not Freemon::Demo.enabled?
  end

  test "the demo is the demo" do
    Rails.configuration.x.demo = true

    assert_equal :demo, Freemon::Mode.name
    assert Freemon::Demo.enabled?
  end
end
