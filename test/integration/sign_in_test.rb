# frozen_string_literal: true

require "test_helper"

# ログイン and ログアウト on a hosted instance (what test and development are).
class SignInTest < ActionDispatch::IntegrationTest
  test "a page asks a visitor to sign in, then takes them where they were going" do
    get fiscal_years_url
    assert_redirected_to new_session_url

    follow_redirect!
    assert_response :success
    assert_select "h1", text: "ログイン (Sign in)"
    assert_select "nav", count: 0 # no sidebar before signing in

    post session_url, params: { email_address: user.email_address, password: PASSWORD }
    assert_redirected_to fiscal_years_url
    follow_redirect!
    assert_response :success
    assert_select "nav", text: /#{Regexp.escape(user.email_address)}/
  end

  test "signing in from the sign-in page lands on the home page" do
    post session_url, params: { email_address: user.email_address.upcase, password: PASSWORD }

    assert_redirected_to root_url
    assert_equal user, Session.sole.user
  end

  test "a wrong password and an unknown address get the same answer" do
    answers = [ { email_address: user.email_address, password: "not the password" },
                { email_address: "nobody@example.com", password: PASSWORD } ].map do |attempt|
      post session_url, params: attempt
      assert_redirected_to new_session_url(email_address: attempt[:email_address])
      follow_redirect!
      assert_select "p", text: "メールアドレスまたはパスワードが正しくありません。"
      response.body.gsub(attempt[:email_address], "ADDRESS").gsub(/name="authenticity_token" value="[^"]+"/, "")
    end

    assert_equal answers.first, answers.second
    assert_empty Session.all
  end

  test "a failed sign-in is not left signed in" do
    post session_url, params: { email_address: user.email_address, password: "not the password" }
    get fiscal_years_url

    assert_redirected_to new_session_url
  end

  test "signing out ends the session, on the server too" do
    session = sign_in
    get fiscal_years_url
    assert_response :success

    delete session_url
    assert_redirected_to new_session_url
    assert_not Session.exists?(session.id)

    get fiscal_years_url
    assert_redirected_to new_session_url
  end

  test "a cookie for a session that has been ended no longer signs in" do
    sign_in.destroy

    get fiscal_years_url
    assert_redirected_to new_session_url
  end

  test "a session cookie that wasn't signed by the app is ignored" do
    cookies["session_id"] = user.sessions.create!.id.to_s

    get fiscal_years_url
    assert_redirected_to new_session_url
  end

  test "the sign-in page sends someone who is signed in to the home page" do
    sign_in

    get new_session_url
    assert_redirected_to root_url
  end

  test "a form sent after the session ended goes to sign-in, and is not replayed afterwards" do
    post fiscal_years_url, params: { fiscal_year: { year: 2099, filing_type: "blue_65" } }
    assert_redirected_to new_session_url
    assert_not FiscalYear.exists?(year: 2099)

    post session_url, params: { email_address: user.email_address, password: PASSWORD }
    assert_redirected_to root_url
  end

  test "the health check needs no sign-in" do
    get rails_health_check_url
    assert_response :success
  end
end
