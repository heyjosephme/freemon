# frozen_string_literal: true

require "test_helper"

class Freemon::LocaleTest < ActiveSupport::TestCase
  test "the browser's first language that the app speaks wins" do
    assert_equal "en", Freemon::Locale.from_accept_language("en-US,en;q=0.9,ja;q=0.8")
    assert_equal "ja", Freemon::Locale.from_accept_language("ja,en-US;q=0.9,en;q=0.8")
    assert_equal "en", Freemon::Locale.from_accept_language("fr-FR,fr;q=0.9,en;q=0.5,ja;q=0.4")
  end

  test "Chinese is Simplified Chinese; a reader of Traditional gets the next language they asked for" do
    assert_equal "zh-CN", Freemon::Locale.from_accept_language("zh-CN,zh;q=0.9,en;q=0.8")
    assert_equal "zh-CN", Freemon::Locale.from_accept_language("zh")
    assert_equal "zh-CN", Freemon::Locale.from_accept_language("zh-Hans-CN, ja;q=0.5")
    assert_equal "zh-CN", Freemon::Locale.from_accept_language("zh-SG")
    assert_equal "en", Freemon::Locale.from_accept_language("zh-TW,en;q=0.8")
    assert_equal "ja", Freemon::Locale.from_accept_language("zh-Hant-HK,ja;q=0.8,en;q=0.7")
    assert_nil Freemon::Locale.from_accept_language("zh-HK")
    assert_equal "zh-CN", Freemon::Locale.normalize("zh-cn")
    assert_equal "简体中文", Freemon::Locale.choices.to_h.fetch("zh-CN")
  end

  test "quality decides the order, not the position" do
    assert_equal "ja", Freemon::Locale.from_accept_language("en;q=0.3, ja;q=0.9")
    assert_equal "en", Freemon::Locale.from_accept_language("ja;q=0, en;q=0.1")
  end

  test "a browser that asks for nothing the app speaks gets no answer" do
    assert_nil Freemon::Locale.from_accept_language("fr-FR,de;q=0.8")
    assert_nil Freemon::Locale.from_accept_language("*")
    assert_nil Freemon::Locale.from_accept_language("")
    assert_nil Freemon::Locale.from_accept_language(nil)
    assert_nil Freemon::Locale.from_accept_language(";;,,q=1")
  end

  test "a stored value is matched to an available locale, whatever its case" do
    assert_equal "en", Freemon::Locale.normalize("EN")
    assert_equal "ja", Freemon::Locale.normalize(:ja)
    assert_nil Freemon::Locale.normalize("fr")
    assert_nil Freemon::Locale.normalize(nil)
    assert_nil Freemon::Locale.normalize("../../etc/passwd")
  end

  test "every available locale has a name for the switcher" do
    assert_equal Freemon::Locale.available, Freemon::Locale.choices.map(&:first)
    assert_equal "日本語", Freemon::Locale.choices.to_h.fetch("ja")
  end
end
