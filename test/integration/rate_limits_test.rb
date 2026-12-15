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
    turn_mail_on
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

  test "sending the verification mail again allows five an hour from one address" do
    turn_mail_on
    unverified = create_user(verified: false)

    counting do
      post session_url, params: { email_address: unverified.email_address, password: PASSWORD } # the "check your inbox" page
      assert_enqueued_emails(5) { 5.times { post email_verification_url } }

      assert_no_enqueued_emails do
        post email_verification_url
        assert_redirected_to email_verification_url
        follow_redirect!
        assert_select "p", text: I18n.t("flash.sign_in_pages.try_later")
      end

      travel 1.hour + 1.second do
        assert_enqueued_emails(1) { post email_verification_url }
      end
    end
  end

  test "verification links allow ten tries in three minutes from one address" do
    turn_mail_on
    unverified = create_user(verified: false)

    counting do
      5.times { get verify_email_url("not-a-token") }
      5.times { post verify_email_url("not-a-token") } # opening and confirming count together

      post verify_email_url(unverified.generate_token_for(:email_verification))
      assert_redirected_to new_session_url
      follow_redirect!
      assert_select "p", text: I18n.t("flash.sign_in_pages.try_later")
      assert_not unverified.reload.verified?
    end
  end

  test "with mail, sign-up still allows five attempts an hour, and the sixth sends nothing" do
    turn_mail_on
    counting do
      assert_enqueued_emails(5) do
        5.times { |n| post sign_up_url, params: { email_address: "new-#{n}@example.com", password: PASSWORD, password_confirmation: PASSWORD } }
      end

      assert_no_enqueued_emails do
        assert_no_difference -> { User.count } do
          post sign_up_url, params: { email_address: "new@example.com", password: PASSWORD, password_confirmation: PASSWORD }
        end
      end
      assert_redirected_to sign_up_url
    end
  end

  test "the limits are separate: failed sign-ins don't use up password resets" do
    turn_mail_on
    counting do
      11.times { post session_url, params: { email_address: user.email_address, password: "wrong" } }

      post passwords_url, params: { email_address: user.email_address }
      assert_redirected_to new_session_url
    end
  end

  test "the account page allows ten tries at the current password in three minutes, for the password and the address together" do
    sign_in
    counting do
      5.times do
        patch password_account_settings_url, params: { current_password: "wrong", password: PASSWORD.reverse, password_confirmation: PASSWORD.reverse }
        assert_response :unprocessable_entity
        patch email_account_settings_url, params: { email_address: "new@example.com", current_password: "wrong" }
        assert_response :unprocessable_entity
      end

      # Even the right password has to wait.
      patch password_account_settings_url, params: { current_password: PASSWORD, password: PASSWORD.reverse, password_confirmation: PASSWORD.reverse }
      assert_redirected_to account_settings_url
      follow_redirect!
      assert_select "p", text: I18n.t("flash.sign_in_pages.try_later")
      patch email_account_settings_url, params: { email_address: "new@example.com", current_password: PASSWORD }
      assert_redirected_to account_settings_url
      assert_equal I18n.t("flash.sign_in_pages.try_later"), flash[:alert]

      user.reload
      assert user.authenticate(PASSWORD)
      assert_not_equal "new@example.com", user.email_address

      patch account_settings_url, params: { user: { display_name: "太郎", locale: "ja" } } # the name isn't a guess at anything
      assert_equal "太郎", user.reload.display_name

      travel 3.minutes + 1.second do
        patch email_account_settings_url, params: { email_address: "new@example.com", current_password: PASSWORD }
        assert_equal "new@example.com", user.reload.email_address
      end
    end
  end

  test "the link of a change of address allows ten tries in three minutes, opening and confirming together" do
    turn_mail_on
    user.update!(unconfirmed_email_address: "new@example.com")
    counting do
      10.times do
        get email_change_url("not-a-token")
        assert_redirected_to new_session_url
      end

      post email_change_url(user.generate_token_for(:email_change))
      assert_redirected_to new_session_url
      assert_equal I18n.t("flash.sign_in_pages.try_later"), flash[:alert]
      assert_not_equal "new@example.com", user.reload.email_address
    end
  end

  private

  def counting(&) = Freemon::RateLimit.counting_in(ActiveSupport::Cache::MemoryStore.new, &)
end
