# frozen_string_literal: true

require "test_helper"

# The limits count in Rails.cache, which counts nothing in test, so these put
# a real store in for the duration (Freemon::RateLimit).
class RateLimitsTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  test "sign-in allows ten attempts in three minutes from one address" do
    counting do
      10.times do
        post session_url, params: { email_address: user.email_address, password: "wrong" }
        follow_redirect!
        assert_select "p", text: "メールアドレスまたはパスワードが正しくありません。"
      end

      # Even the right password has to wait.
      post session_url, params: { email_address: user.email_address, password: PASSWORD }
      assert_redirected_to new_session_url
      follow_redirect!
      assert_select "p", text: I18n.t("flash.sign_in_pages.try_later")
      assert_empty Session.all

      post session_url, params: { email_address: user.email_address, password: PASSWORD }, headers: { "REMOTE_ADDR" => "203.0.113.7" }
      assert_redirected_to root_url # someone else, somewhere else
    end
  end

  test "sign-in attempts are allowed again after three minutes" do
    counting do
      11.times { post session_url, params: { email_address: user.email_address, password: "wrong" } }

      travel 3.minutes + 1.second do
        post session_url, params: { email_address: user.email_address, password: PASSWORD }
        assert_redirected_to root_url
      end
    end
  end

  test "password reset allows ten requests in three minutes, counting new passwords too" do
    counting do
      9.times { post passwords_url, params: { email_address: "nobody@example.com" } }
      put password_url("not-a-token"), params: { password: "x" }
      assert_redirected_to new_password_url
      follow_redirect!
      assert_select "p", text: "再設定用のリンクが無効か、期限が切れています。もう一度お試しください。"

      post passwords_url, params: { email_address: user.email_address }
      assert_redirected_to new_password_url
      follow_redirect!
      assert_select "p", text: I18n.t("flash.sign_in_pages.try_later")
    end
    assert_no_enqueued_emails
  end

  test "sign-up allows five attempts an hour from one address" do
    counting do
      5.times do |n|
        post sign_up_url, params: { email_address: "new-#{n}@example.com", password: "short", password_confirmation: "short" }
        assert_response :unprocessable_entity
      end

      assert_no_difference -> { User.count } do
        post sign_up_url, params: { email_address: "new@example.com", password: PASSWORD, password_confirmation: PASSWORD }
      end
      assert_redirected_to sign_up_url
      follow_redirect!
      assert_select "p", text: I18n.t("flash.sign_in_pages.try_later")

      travel 1.hour + 1.second do
        assert_difference -> { User.count }, 1 do
          post sign_up_url, params: { email_address: "new@example.com", password: PASSWORD, password_confirmation: PASSWORD }
        end
      end
    end
  end

  test "the limits are separate: failed sign-ins don't use up password resets" do
    counting do
      11.times { post session_url, params: { email_address: user.email_address, password: "wrong" } }

      post passwords_url, params: { email_address: user.email_address }
      assert_redirected_to new_session_url
    end
  end

  private

  def counting(&) = Freemon::RateLimit.counting_in(ActiveSupport::Cache::MemoryStore.new, &)
end
