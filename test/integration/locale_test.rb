# frozen_string_literal: true

require "test_helper"

# Which language a request is answered in (the Localization concern), in each
# of the three modes. <html lang> says which one a page was rendered in.
class LocaleTest < ActionDispatch::IntegrationTest
  ENGLISH_BROWSER = { "Accept-Language" => "en-US,en;q=0.9" }.freeze
  JAPANESE_BROWSER = { "Accept-Language" => "ja,en;q=0.5" }.freeze

  teardown do
    Rails.configuration.x.personal = false
    Rails.configuration.x.demo = false
  end

  # --- signed out

  test "signed out, the browser's language decides, and Japanese is the default" do
    get new_session_url, headers: ENGLISH_BROWSER
    assert_language "en"

    get new_session_url, headers: JAPANESE_BROWSER
    assert_language "ja"

    get new_session_url, headers: { "Accept-Language" => "fr-FR,de;q=0.8" }
    assert_language "ja"

    get new_session_url
    assert_language "ja"
  end

  test "a Chinese browser is answered in Simplified Chinese, and the switcher offers all three" do
    get new_session_url, headers: { "Accept-Language" => "zh-CN,zh;q=0.9,en;q=0.8" }

    assert_language "zh-CN"
    assert_select "h1", text: "登录"
    assert_select "#language-switcher button[name=locale]", count: 2
    assert_equal %w[日本語 English 简体中文], css_select("#language-switcher [lang]").map { |choice| choice.text.strip }
  end

  test "a user who reads Chinese gets the app, its mistakes and its mail in Chinese" do
    user.update!(locale: "zh-CN")
    fiscal_year = book.fiscal_years.create!(year: 2099)
    sign_in

    get fiscal_year_expenses_url(fiscal_year), headers: JAPANESE_BROWSER
    assert_language "zh-CN"
    assert_select "nav a", text: "经费"

    post fiscal_year_expenses_url(fiscal_year), params: { expense: { description: "", amount: 1_000, date: "2099-05-01" } }
    assert_response :unprocessable_entity
    assert_select "p", text: "请填写此项"

    assert_equal "重设 Freemon 密码", PasswordsMailer.reset(user).subject
  end

  test "signed out, the switcher's choice is remembered over the browser's language" do
    get new_session_url, headers: JAPANESE_BROWSER
    assert_select "#language-switcher button[name=locale][value=en]", text: "English"
    assert_select "#language-switcher [aria-current]", text: "日本語"

    patch locale_url, params: { locale: "en" }, headers: JAPANESE_BROWSER.merge("Referer" => new_session_url)
    assert_redirected_to new_session_url

    get new_session_url, headers: JAPANESE_BROWSER
    assert_language "en"
    get new_password_url, headers: JAPANESE_BROWSER
    assert_language "en"
    get sign_up_url, headers: JAPANESE_BROWSER
    assert_language "en"
  end

  test "the switcher refuses a language the app doesn't speak" do
    patch locale_url, params: { locale: "fr" }
    assert_response :unprocessable_entity

    get new_session_url
    assert_language "ja"
  end

  test "the pages before signing in are written in the language they are shown in" do
    get new_session_url, headers: ENGLISH_BROWSER
    assert_select "h1", text: "Sign in"
    assert_select "label", text: "Email"
    assert_select "a", text: "Forgot your password?"

    get new_session_url, headers: JAPANESE_BROWSER
    assert_select "h1", text: "ログイン"

    post session_url, params: { email_address: "nobody@example.com", password: "wrong" }, headers: ENGLISH_BROWSER
    follow_redirect!(headers: ENGLISH_BROWSER.dup)
    assert_select "p", text: "The email address or password is incorrect."
  end

  test "a sign-up in English gets its mistakes and its welcome in English, and books named in English" do
    post sign_up_url, headers: ENGLISH_BROWSER, params: { email_address: "hanako@example.com", password: "short", password_confirmation: "shor" }
    assert_response :unprocessable_entity
    assert_select "p", text: "The password must be at least 12 characters"
    assert_select "p", text: "The two passwords don't match"

    travel_to Time.zone.local(2031, 5, 10) do
      post sign_up_url, headers: ENGLISH_BROWSER, params: { email_address: "hanako@example.com", password: PASSWORD, password_confirmation: PASSWORD }
      follow_redirect!(headers: ENGLISH_BROWSER.dup) while response.redirect?
    end
    assert_select "p", text: "Welcome. Your books for 2031 are ready. You can change the type of tax return under Settings."
    assert_equal "My books", User.find_by!(email_address: "hanako@example.com").books.sole.name
  end

  test "a sign-up in Japanese names the first book in Japanese" do
    post sign_up_url, headers: JAPANESE_BROWSER, params: { email_address: "taro@example.com", password: PASSWORD, password_confirmation: PASSWORD }

    assert_equal "帳簿", User.find_by!(email_address: "taro@example.com").books.sole.name
  end

  # --- signing up and in

  test "a new user gets the language the sign-up page was showing" do
    post sign_up_url, headers: ENGLISH_BROWSER,
                      params: { email_address: "hanako@example.com", password: PASSWORD, password_confirmation: PASSWORD }

    assert_equal "en", User.find_by!(email_address: "hanako@example.com").locale
    follow_redirect!(headers: JAPANESE_BROWSER.dup) while response.redirect?
    assert_language "en"
  end

  test "a new user who chose a language on the way in keeps that one" do
    patch locale_url, params: { locale: "ja" }, headers: ENGLISH_BROWSER
    post sign_up_url, headers: ENGLISH_BROWSER,
                      params: { email_address: "hanako@example.com", password: PASSWORD, password_confirmation: PASSWORD }

    assert_equal "ja", User.find_by!(email_address: "hanako@example.com").locale
  end

  test "signed in, the user's own setting decides, whatever the browser and the cookie say" do
    user.update!(locale: "en")
    book.fiscal_years.create!(year: 2099)
    patch locale_url, params: { locale: "ja" } # signed out: a cookie only
    sign_in

    get fiscal_years_url, headers: JAPANESE_BROWSER
    assert_language "en"
  end

  test "signed in, the switcher changes the user, for every browser they use" do
    book.fiscal_years.create!(year: 2099)
    sign_in

    get fiscal_years_url
    assert_language "ja"
    assert_select "nav #language-switcher"

    patch locale_url, params: { locale: "en" }, headers: { "Referer" => fiscal_years_url }
    assert_redirected_to fiscal_years_url
    assert_equal "en", user.reload.locale

    open_session do |elsewhere|
      elsewhere.extend(SignInHelper::Requests)
      elsewhere.sign_in(user)
      elsewhere.get fiscal_years_url, headers: JAPANESE_BROWSER
      assert_equal "en", elsewhere.css_select("html").first["lang"]
    end
  end

  test "after signing out, the sign-in page stays in the user's language" do
    user.update!(locale: "en")

    post session_url, params: { email_address: user.email_address, password: PASSWORD }, headers: JAPANESE_BROWSER
    delete session_url, headers: JAPANESE_BROWSER
    follow_redirect!(headers: JAPANESE_BROWSER.dup)

    assert_language "en"
  end

  test "a user's language has to be one the app speaks" do
    assert_not user.update(locale: "fr")
    assert_equal "ja", create_user.locale
  end

  # --- the demo

  test "the demo follows each visitor's browser and switcher, and never writes its shared user" do
    Rails.configuration.x.demo = true
    fiscal_year = book.fiscal_years.create!(year: 2099)

    get fiscal_year_url(fiscal_year), headers: ENGLISH_BROWSER
    assert_language "en"
    get fiscal_year_url(fiscal_year), headers: JAPANESE_BROWSER
    assert_language "ja"

    patch locale_url, params: { locale: "en" }, headers: JAPANESE_BROWSER
    get fiscal_year_url(fiscal_year), headers: JAPANESE_BROWSER
    assert_language "en"
    assert_equal "ja", user.reload.locale

    # Another visitor is not affected.
    open_session do |visitor|
      visitor.get fiscal_year_url(fiscal_year), headers: JAPANESE_BROWSER
      assert_equal "ja", visitor.css_select("html").first["lang"]
    end
  end

  test "the demo ignores the language of its user" do
    Rails.configuration.x.demo = true
    user.update!(locale: "en")
    fiscal_year = book.fiscal_years.create!(year: 2099)

    get fiscal_year_url(fiscal_year), headers: JAPANESE_BROWSER
    assert_language "ja"
  end

  # --- the personal instance

  test "the personal instance is Japanese until its owner says otherwise, whatever the browser asks for" do
    Rails.configuration.x.personal = true
    fiscal_year = book.fiscal_years.create!(year: 2099)

    get fiscal_year_url(fiscal_year), headers: ENGLISH_BROWSER
    assert_language "ja"

    patch locale_url, params: { locale: "en" }, headers: ENGLISH_BROWSER
    assert_equal "en", user.reload.locale

    get fiscal_year_url(fiscal_year), headers: JAPANESE_BROWSER
    assert_language "en"
  end

  test "the personal instance's login screen, for a request from elsewhere, is in the owner's language" do
    Rails.configuration.x.personal = true
    user.update!(locale: "en")

    get new_session_url, headers: JAPANESE_BROWSER, env: { "REMOTE_ADDR" => "203.0.113.7" }

    assert_response :success
    assert_language "en"
  end

  private

  def assert_language(locale)
    assert_select "html[lang=?]", locale
    assert_select "#language-switcher [aria-current]", text: Freemon::Locale::NAMES.fetch(locale)
  end
end
