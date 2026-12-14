# frozen_string_literal: true

require "application_system_test_case"

# In a real browser: the language switcher, with Turbo replacing the page.
class LanguageTest < ApplicationSystemTestCase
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
end
