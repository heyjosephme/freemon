# frozen_string_literal: true

require "application_system_test_case"

# In a real browser: the language switcher, with Turbo replacing the page.
class LanguageTest < ApplicationSystemTestCase
  test "choosing a language in the sidebar's account menu changes the page in place, and <html lang> with it" do
    book.fiscal_years.create!(year: 2099)
    sign_in
    visit fiscal_years_path
    assert_selector "html[lang=ja]"

    choose_language "English"

    assert_selector "html[lang=en]"
    assert_current_path fiscal_years_path
    open_language_menu
    assert_selector "#language-switcher [aria-current]", text: "English"
    find("h1").click # and an outside click closes it
    assert_no_selector "#language-switcher"
    assert_equal "en", user.reload.locale

    choose_language "日本語"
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
  # draws only its own country's. So each language asks for its own stack (the
  # design tokens' fontStack), and Japanese inside another language's page asks
  # for the Japanese one.
  test "each language's text asks for the design tokens' font stack for that language" do
    book.fiscal_years.create!(year: 2099)
    sign_in

    visit accounts_path
    assert_selector "html[lang=ja]"
    assert_equal stack("ja"), font_families("body")
    assert_equal stack("ja"), font_families("h1"), "titles have no face of their own"
    assert_equal "600", font_weight("h1")

    choose_language "English"
    assert_selector "html[lang=en]"
    assert_equal stack("en"), font_families("body")
    assert_equal stack("en"), font_families("h1")
    # An official term's original, marked lang="ja" on the way out.
    assert_selector "h2 span[lang=ja]", text: "資産"
    assert_equal stack("ja"), font_families("h2 span[lang=ja]")
    assert_equal stack("ja"), font_families("#language-switcher [lang=ja]")
    assert_equal stack("zh-CN"), font_families("#language-switcher [lang=zh-CN]")

    choose_language "简体中文"
    assert_selector "html[lang=zh-CN]"
    assert_equal stack("zh-CN"), font_families("body")
    assert_equal stack("zh-CN"), font_families("h1")
    assert_selector "h2 span[lang=ja]", text: "資産"
    assert_equal stack("ja"), font_families("h2 span[lang=ja]")
  end

  # Which fonts the browser really drew with. They are the app's own web fonts,
  # so this holds on any machine, whatever is installed on it.
  test "a Japanese page is drawn with Inter and Noto Sans JP, and fetches no Chinese font" do
    book.fiscal_years.create!(year: 2099)
    sign_in
    visit accounts_path
    assert_selector "html[lang=ja]"

    assert_equal [ "Noto Sans JP" ], drawn_with("h1")       # 勘定科目一覧
    assert_equal [ "Inter" ], drawn_with("tbody td:first-child")         # an account's code: 101
    assert_equal [ "Noto Sans JP" ], drawn_with("tbody td:nth-child(2)") # and its name: 現金
    assert_empty fonts_fetched.grep(/noto-sans-sc/)
    assert_empty stylesheets.grep(/noto-sans-sc/), "the Chinese font's stylesheet isn't linked"
  end

  test "an English page is drawn with Inter, and the Japanese inside it with Noto Sans JP" do
    user.update!(locale: "en")
    book.fiscal_years.create!(year: 2099)
    sign_in
    visit accounts_path
    assert_selector "html[lang=en]"

    # The marked span has no box of its own, so ask about the heading around it.
    assert_selector "h2 span[lang=ja]", text: "資産"
    assert_equal [ "Inter", "Noto Sans JP" ], drawn_with("h2").sort
    assert_empty fonts_fetched.grep(/noto-sans-sc/)
  end

  test "a Chinese page is drawn with Inter and Noto Sans SC, and the Japanese inside it with Noto Sans JP" do
    user.update!(locale: "zh-CN")
    book.fiscal_years.create!(year: 2099)
    sign_in
    visit accounts_path
    assert_selector "html[lang=zh-CN]"

    assert_equal [ "Noto Sans JP", "Noto Sans SC" ], drawn_with("h1").sort # 会计科目（勘定科目）列表
    assert_equal [ "Noto Sans JP", "Noto Sans SC" ], drawn_with("h2").sort # 资产（資産）
    assert_equal [ "Noto Sans JP", "Noto Sans SC" ], drawn_with("nav a[aria-current]").sort # the same in the sidebar
    assert_equal [ "Noto Sans SC" ], drawn_with("tbody td:last-child a")   # 编辑
    assert_equal [ "Inter" ], drawn_with("tbody td:first-child")
  end

  private

  def stack(locale) = Freemon::DesignTokens.font_stack(locale)

  # The font-family an element asks for, as a list of names.
  # In the sidebar the languages are under 言語 in the account menu.
  def choose_language(name)
    open_language_menu
    within("#language-switcher") { click_on name }
  end

  def open_language_menu
    find("#account-menu > summary").click
    # 言語 stays as it was left when the menu closes.
    find("#account-menu details > summary").click if has_no_selector?("#language-switcher", wait: 0)
  end

  def font_families(selector)
    evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).fontFamily")
      .split(",").map { |family| family.strip.delete(%("')) }
  end

  def font_weight(selector)
    evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).fontWeight")
  end

  def stylesheets
    evaluate_script("Array.from(document.querySelectorAll('link[rel=stylesheet]')).map(link => link.href)")
  end

  # The font files this page has asked the server for.
  def fonts_fetched
    evaluate_async_script("const done = arguments[0]; document.fonts.ready.then(() => done(null))")
    evaluate_script("performance.getEntriesByType('resource').map(entry => entry.name).filter(name => name.endsWith('.woff2'))")
  end

  # The fonts the browser used for an element's text (Chrome DevTools
  # Protocol), once the web fonts have arrived. Chrome gives a variable font's
  # name as its file has it, after its lightest weight: "Noto Sans JP Thin".
  def drawn_with(selector)
    evaluate_async_script("const done = arguments[0]; document.fonts.ready.then(() => done(null))")
    browser = page.driver.browser
    browser.execute_cdp("DOM.enable")
    browser.execute_cdp("CSS.enable")
    root = browser.execute_cdp("DOM.getDocument", depth: 0).dig("root", "nodeId")
    node = browser.execute_cdp("DOM.querySelector", nodeId: root, selector: selector).fetch("nodeId")
    browser.execute_cdp("CSS.getPlatformFontsForNode", nodeId: node).fetch("fonts").map { |font| font["familyName"].delete_suffix(" Thin") }.uniq
  end
end
