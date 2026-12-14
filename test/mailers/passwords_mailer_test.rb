# frozen_string_literal: true

require "test_helper"

class PasswordsMailerTest < ActionMailer::TestCase
  test "the reset email goes to the user with a link that finds them again" do
    mail = PasswordsMailer.reset(user)

    assert_equal [ user.email_address ], mail.to
    assert_equal "Freemon パスワードの再設定", mail.subject

    [ mail.text_part, mail.html_part ].each do |part|
      token = part.body.decoded[%r{/passwords/([^/"\s]+)/edit}, 1]
      assert_equal user, User.find_by_password_reset_token!(CGI.unescape(token))
      assert_includes part.body.decoded, "15分間有効"
    end
  end
end
