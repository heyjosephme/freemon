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

  test "the email is in its reader's language, whatever language it was asked for in" do
    user.update!(locale: "en")

    mail = I18n.with_locale(:ja) { PasswordsMailer.reset(user) } # asked for from a Japanese sign-in page

    assert_equal "Reset your Freemon password", mail.subject
    [ mail.text_part, mail.html_part ].each do |part|
      assert_includes part.body.decoded, "This link is valid for 15 minutes."
      assert_no_match(/[\p{Han}\p{Hiragana}\p{Katakana}]/, part.body.decoded)
    end

    user.update!(locale: "ja")
    mail = I18n.with_locale(:en) { PasswordsMailer.reset(user) }
    assert_equal "Freemon パスワードの再設定", mail.subject
    assert_includes mail.text_part.body.decoded, "15分間有効"
  end

  test "the email exists in every language of the interface, with a link that works" do
    I18n.available_locales.each do |locale|
      user.update!(locale: locale.to_s)
      mail = PasswordsMailer.reset(user)

      assert_equal I18n.t("passwords_mailer.reset.subject", locale: locale), mail.subject
      [ mail.text_part, mail.html_part ].each do |part|
        assert_includes part.body.decoded, I18n.t("passwords_mailer.reset.intro", locale: locale)
        token = part.body.decoded[%r{/passwords/([^/"\s]+)/edit}, 1]
        assert_equal user, User.find_by_password_reset_token!(CGI.unescape(token))
      end
    end
  end

  test "an email sent later by the queue is still in its reader's language" do
    user.update!(locale: "en")

    perform_enqueued_jobs { I18n.with_locale(:ja) { PasswordsMailer.reset(user).deliver_later } }

    assert_equal "Reset your Freemon password", ActionMailer::Base.deliveries.last.subject
  end
end
