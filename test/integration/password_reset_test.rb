# frozen_string_literal: true

require "test_helper"

class PasswordResetTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  NEW_PASSWORD = "an entirely new password"

  test "asking for a reset emails a link to a registered address" do
    get new_password_url
    assert_response :success
    assert_select "nav", count: 0

    assert_enqueued_email_with PasswordsMailer, :reset, args: [ user ] do
      post passwords_url, params: { email_address: user.email_address }
    end
    assert_redirected_to new_session_url
  end

  test "an unknown address gets the same answer and no email" do
    answers = [ user.email_address, "nobody@example.com" ].map do |email_address|
      post passwords_url, params: { email_address: email_address }
      assert_redirected_to new_session_url
      follow_redirect!
      assert_select "p", text: "登録済みのメールアドレスであれば、パスワード再設定の案内を送信しました。"
      response.body.gsub(/name="authenticity_token" value="[^"]+"/, "")
    end

    assert_equal answers.first, answers.second
    assert_enqueued_emails 1
  end

  test "the emailed link sets a new password and signs every browser out" do
    old_session = user.sessions.create!

    get edit_password_url(user.password_reset_token)
    assert_response :success

    put password_url(user.password_reset_token), params: { password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD }
    assert_redirected_to new_session_url
    assert_not Session.exists?(old_session.id)

    assert_nil User.authenticate_by(email_address: user.email_address, password: PASSWORD)
    assert_equal user, User.authenticate_by(email_address: user.email_address, password: NEW_PASSWORD)
  end

  test "a link is used up by the password change it made" do
    token = user.password_reset_token
    put password_url(token), params: { password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD }

    get edit_password_url(token)
    assert_redirected_to new_password_url
  end

  test "a link expires" do
    token = user.password_reset_token

    travel 16.minutes do
      get edit_password_url(token)
      assert_redirected_to new_password_url
      follow_redirect!
      assert_select "p", text: "再設定用のリンクが無効か、期限が切れています。もう一度お試しください。"
    end
  end

  test "a made-up link is refused" do
    get edit_password_url("not-a-token")
    assert_redirected_to new_password_url

    put password_url("not-a-token"), params: { password: NEW_PASSWORD, password_confirmation: NEW_PASSWORD }
    assert_redirected_to new_password_url
  end

  test "a password that is too short or doesn't match its confirmation is not saved" do
    token = user.password_reset_token

    assert_no_changes -> { user.reload.password_digest } do
      put password_url(token), params: { password: "short", password_confirmation: "short" }
      assert_response :unprocessable_entity
      assert_select "p", text: "パスワードは12文字以上で入力してください"

      put password_url(token), params: { password: NEW_PASSWORD, password_confirmation: "#{NEW_PASSWORD}?" }
      assert_response :unprocessable_entity
      assert_select "p", text: "確認用のパスワードが一致しません"

      put password_url(token), params: {}
      assert_response :unprocessable_entity
    end
  end
end
