# frozen_string_literal: true

require "test_helper"

# アカウント作成 on a hosted instance with sign-up open and no mail (as in test
# and development): nothing to verify, so signing up signs in. With mail it is
# EmailVerificationTest.
class SignUpTest < ActionDispatch::IntegrationTest
  NEW = { email_address: "hanako@example.com", password: PASSWORD, password_confirmation: PASSWORD }.freeze

  teardown do
    Rails.configuration.x.open_signup = true
    Rails.configuration.x.personal = false
    Rails.configuration.x.demo = false
  end

  test "signing up makes a user, their first book with its accounts and this year, and lands on the dashboard" do
    get sign_up_url
    assert_response :success
    assert_select "nav", count: 0

    travel_to Time.zone.local(2031, 5, 10) do
      assert_difference -> { User.count } => 1, -> { Book.count } => 1 do
        post sign_up_url, params: NEW
      end
      new_user = User.find_by!(email_address: "hanako@example.com")
      new_book = new_user.books.sole

      assert new_book.sole_proprietor?
      assert_equal ChartOfAccounts::DEFAULTS.size, new_book.accounts.count
      assert_equal [ 2031 ], new_book.fiscal_years.pluck(:year)
      assert_equal new_user, Session.sole.user
      assert_not new_user.verified? # nobody checked the address

      assert_redirected_to root_url
      follow_redirect!
      assert_redirected_to fiscal_year_url(new_book.fiscal_years.sole)
      follow_redirect!
      assert_response :success
      assert_select "#year-summary"
      assert_select "p", text: "ようこそ。2031年の帳簿を用意しました。申告の種類は「設定」で変更できます。"
    end
  end

  test "a mistake is explained and nothing is made" do
    assert_no_changes -> { [ User.count, Book.count, Session.count ] } do
      post sign_up_url, params: NEW.merge(password: "short", password_confirmation: "short")
      assert_response :unprocessable_entity
      assert_select "p", text: "パスワードは12文字以上で入力してください"
      assert_select "input[name=email_address][value='hanako@example.com']"

      post sign_up_url, params: NEW.merge(password_confirmation: "something else")
      assert_response :unprocessable_entity
      assert_select "p", text: "確認用のパスワードが一致しません"

      post sign_up_url, params: NEW.merge(email_address: "hanako")
      assert_response :unprocessable_entity
      assert_select "p", text: "メールアドレスの形式が正しくありません"

      post sign_up_url, params: {}
      assert_response :unprocessable_entity
    end
  end

  test "a registered address is refused without saying that it is registered" do
    create_user(email_address: "hanako@example.com")

    assert_no_changes -> { [ User.count, Book.count, Session.count ] } do
      post sign_up_url, params: NEW
    end
    assert_response :unprocessable_entity
    assert_select "p", text: I18n.t("flash.registrations.refused")
    assert_no_match(/使えません|登録済み/, response.body)

    # With another mistake as well, only the other mistake is reported, as for anyone.
    post sign_up_url, params: NEW.merge(password: "short", password_confirmation: "short")
    taken = response.body
    post sign_up_url, params: NEW.merge(email_address: "nobody@example.com", password: "short", password_confirmation: "short")
    free = response.body

    strip = ->(html) { html.gsub(/name="authenticity_token" value="[^"]+"/, "").gsub(/(hanako|nobody)@example\.com/, "ADDRESS") }
    assert_equal strip.(free), strip.(taken)
  end

  test "someone who is signed in has no use for the page" do
    sign_in

    get sign_up_url
    assert_redirected_to root_url
  end

  test "the sign-in page links to sign-up only while it is open" do
    get new_session_url
    assert_select "a[href='#{sign_up_path}']", text: "アカウントを作成"

    Rails.configuration.x.open_signup = false
    get new_session_url
    assert_select "a[href='#{sign_up_path}']", count: 0
  end

  test "with sign-up closed the page doesn't exist and nobody can be made" do
    Rails.configuration.x.open_signup = false

    get sign_up_url
    assert_response :not_found

    assert_no_difference -> { User.count } do
      post sign_up_url, params: NEW
    end
    assert_response :not_found
  end

  test "the personal instance and the demo never take sign-ups, whatever the setting" do
    Rails.configuration.x.personal = true
    assert_not Freemon::Mode.open_signup?
    assert_no_difference -> { User.count } do
      post sign_up_url, params: NEW, headers: { "REMOTE_ADDR" => "203.0.113.7" } # not the owner's machine
    end
    assert_response :not_found

    Rails.configuration.x.personal = false
    Rails.configuration.x.demo = true
    assert_not Freemon::Mode.open_signup?
    assert_no_difference -> { User.count } do
      post sign_up_url, params: NEW
    end
    assert_response :service_unavailable # the demo has no book in this test, and no accounts ever
  end

  test "sign-up is open in development and test, and closed in production unless OPEN_SIGNUP says so" do
    setting = ->(environment, value) do
      script = "print Rails.configuration.x.open_signup"
      env = { "RAILS_ENV" => environment, "OPEN_SIGNUP" => value, "SECRET_KEY_BASE" => "x" * 64,
              "RAILS_LOG_LEVEL" => "error" } # production logs to standard output, and warns about open sign-up without mail
      IO.popen(env, [ "bin/rails", "runner", script ], chdir: Rails.root.to_s, err: File::NULL, &:read)
    end

    assert_equal "true", setting.("development", nil)
    assert_equal "false", setting.("production", nil)
    assert_equal "true", setting.("production", "1")
    assert_equal "false", setting.("development", "0")
  end
end
