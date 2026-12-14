# frozen_string_literal: true

require "application_system_test_case"

# In a real browser: the language switcher, with Turbo replacing the page.
class LanguageTest < ApplicationSystemTestCase
  CHINESE_FONTS = [ "PingFang SC", "Songti SC", "Heiti SC", "STSong", "Hiragino Sans GB" ].freeze

  test "choosing a language in the sidebar changes the page in place, and <html lang> with it" do
    book.fiscal_years.create!(year: 2099)
    sign_in
    visit fiscal_years_path
    assert_selector "html[lang=ja]"

    within("#language-switcher") { click_on "English" }

    assert_selector "html[lang=en]"
    assert_current_path fiscal_years_path
    assert_selector "#language-switcher [aria-current]", text: "English"
    assert_equal "en", user.reload.locale

    within("#language-switcher") { click_on "日本語" }
    assert_selector "html[lang=ja]"
  end

  test "the sign-in page follows the browser, has the switcher too, and signing in keeps to the user's own language" do
    visit new_session_path
    assert_selector "html[lang=ja]" # the test browser asks for Japanese

    within("#language-switcher") { click_on "English" }
    assert_selector "html[lang=en]"
    visit new_password_path
    assert_selector "html[lang=en]"

    within("#language-switcher") { click_on "日本語" }
    book.fiscal_years.create!(year: 2099)
    user.update!(locale: "en")
    sign_in
    assert_selector "html[lang=en]"
  end

  # Japanese and Chinese share code points but not glyph shapes, and a font
  # draws only its own country's. So each language asks for its own fonts
  # first, and Japanese inside another language's page asks for Japanese ones.
  test "each language's text asks for that language's fonts" do
    book.fiscal_years.create!(year: 2099)
    sign_in

    visit accounts_path
    assert_match(/\A"?Hiragino Sans/, font_family("body"))
    assert_match(/\A"?Hiragino Mincho/, font_family("h1"))

    within("#language-switcher") { click_on "English" }
    assert_selector "html[lang=en]"
    assert_match(/\Asystem-ui/, font_family("body"))
    # An official term's original, marked lang="ja" on the way out.
    assert_selector "h2 span[lang=ja]", text: "資産"
    assert_match(/\A"?Hiragino Sans/, font_family("h2 span[lang=ja]"))
    assert_match(/\A"?Hiragino Sans/, font_family("#language-switcher [lang=ja]"))
    assert_match(/\A"?PingFang SC/, font_family("#language-switcher [lang=zh-CN]"))

    within("#language-switcher") { click_on "简体中文" }
    assert_selector "html[lang=zh-CN]"
    assert_match(/\A"?PingFang SC/, font_family("body"))
    assert_match(/\A"?Songti SC/, font_family("h1"))
    assert_selector "h2 span[lang=ja]", text: "資産"
    assert_match(/\A"?Hiragino Sans/, font_family("h2 span[lang=ja]"))
  end

  # Which font the browser really drew with, where the fonts are installed
  # (a Mac): the check above only says what was asked for.
  test "on a Mac, Japanese inside an English page is drawn with a Japanese font" do
    skip "needs macOS's fonts" unless RUBY_PLATFORM.include?("darwin")

    user.update!(locale: "en")
    book.fiscal_years.create!(year: 2099)
    sign_in
    visit accounts_path

    # The marked span has no box of its own, so ask about the heading around it:
    # its Latin from the system's font, its Japanese from a Japanese one.
    assert_selector "h2 span[lang=ja]", text: "資産"
    assert_includes drawn_with("h2"), "Hiragino Sans"
    assert_empty drawn_with("h2") & CHINESE_FONTS
    assert_empty drawn_with("h1") & CHINESE_FONTS
  end

  test "on a Mac, Chinese is drawn with Chinese fonts, the Japanese inside it with Japanese ones, and a Japanese page with none of the Chinese" do
    skip "needs macOS's fonts" unless RUBY_PLATFORM.include?("darwin")

    book.fiscal_years.create!(year: 2099)
    sign_in
    visit accounts_path
    assert_empty drawn_with("h1") & CHINESE_FONTS, "a Japanese heading"
    assert_empty drawn_with("h2") & CHINESE_FONTS, "a Japanese card title"
    assert_empty drawn_with("table") & CHINESE_FONTS, "Japanese account names"

    user.update!(locale: "zh-CN")
    visit accounts_path
    assert_selector "html[lang=zh-CN]"
    assert_includes drawn_with("h1"), "Songti SC"        # 会计科目（勘定科目）列表: the Chinese
    assert_includes drawn_with("h1"), "Hiragino Mincho ProN" # and the original inside it
    assert_includes drawn_with("h2"), "PingFang SC"      # 资产（資産）
    assert_includes drawn_with("h2"), "Hiragino Sans"
    assert_includes drawn_with("nav a[aria-current]"), "PingFang SC" # 会计科目 in the sidebar
  end

  private

  def font_family(selector)
    evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).fontFamily")
  end

  # The fonts the browser used for an element's text (Chrome DevTools Protocol).
  def drawn_with(selector)
    browser = page.driver.browser
    browser.execute_cdp("DOM.enable")
    browser.execute_cdp("CSS.enable")
    root = browser.execute_cdp("DOM.getDocument", depth: 0).dig("root", "nodeId")
    node = browser.execute_cdp("DOM.querySelector", nodeId: root, selector: selector).fetch("nodeId")
    browser.execute_cdp("CSS.getPlatformFontsForNode", nodeId: node).fetch("fonts").map { |font| font["familyName"] }
  end
end
