# frozen_string_literal: true

require "test_helper"

# A cached fragment holds text in one language, so it must never be served in
# another. Nothing calls `cache` yet; this holds the line for when something does.
class FragmentCacheTest < ActiveSupport::TestCase
  class Greeting < Views::Base
    STORE = ActiveSupport::Cache::MemoryStore.new
    RENDERS = Hash.new(0)

    def cache_store = STORE

    def view_template
      cache("greeting") { stamp }
      low_level_cache([ "by", "hand" ]) { stamp }
    end

    def stamp
      RENDERS[I18n.locale] += 1
      p { I18n.locale.to_s }
    end
  end

  # phlex-rails only caches where Rails does, which is not in test.
  setup do
    @perform_caching = Rails.application.config.action_controller.perform_caching
    Rails.application.config.action_controller.perform_caching = true
    Greeting::STORE.clear
    Greeting::RENDERS.clear
  end

  teardown { Rails.application.config.action_controller.perform_caching = @perform_caching }

  test "a fragment cached in one language is not served in another" do
    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) do
        assert_equal "<p>#{locale}</p><p>#{locale}</p>", Greeting.new.call, "first rendering in #{locale}"
        assert_equal "<p>#{locale}</p><p>#{locale}</p>", Greeting.new.call, "from the cache in #{locale}"
      end
    end
  end

  test "each language has a cache of its own, which is used" do
    I18n.available_locales.each { |locale| I18n.with_locale(locale) { 3.times { Greeting.new.call } } }

    assert_equal I18n.available_locales.to_h { |locale| [ locale, 2 ] }, Greeting::RENDERS
  end

  test "the app's views cache in Rails.cache" do
    assert_same Rails.cache, Views::Base.allocate.send(:cache_store)
  end
end
