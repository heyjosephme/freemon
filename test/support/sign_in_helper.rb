# frozen_string_literal: true

# Signing in, for request tests (the session cookie is set directly) and for
# system tests (through the ログイン form, as a person would). Without an
# argument it is the default `user` of test_helper.rb.
module SignInHelper
  module Requests
    def sign_in(user = self.user)
      session = user.sessions.create!

      ActionDispatch::TestRequest.create.cookie_jar.tap do |cookie_jar|
        cookie_jar.signed[:session_id] = session.id
        cookies["session_id"] = cookie_jar[:session_id]
      end
      session
    end

    def sign_out
      cookies.delete("session_id")
    end
  end

  module System
    def sign_in(user = self.user, password: ActiveSupport::TestCase::PASSWORD)
      visit new_session_path
      fill_in "メールアドレス (Email)", with: user.email_address
      fill_in "パスワード (Password)", with: password
      click_on "ログイン"
      assert_no_field "パスワード (Password)" # the redirect has landed
    end
  end
end

ActiveSupport.on_load(:action_dispatch_integration_test) { include SignInHelper::Requests }
ActiveSupport.on_load(:action_dispatch_system_test_case) { include SignInHelper::System }
