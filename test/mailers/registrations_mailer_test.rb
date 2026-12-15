# frozen_string_literal: true

require "test_helper"

class RegistrationsMailerTest < ActionMailer::TestCase
  test "the verification email goes to the user with a link that finds them again" do
    waiting = create_user(verified: false)
    mail = RegistrationsMailer.verify(waiting)

    assert_equal [ waiting.email_address ], mail.to
    assert_equal "Freemon メールアドレスの確認", mail.subject

    [ mail.text_part, mail.html_part ].each do |part|
      token = part.body.decoded[%r{/email_verification/([^/"\s]+)}, 1]
      assert_equal waiting, User.find_by_token_for(:email_verification, CGI.unescape(token))
      assert_includes part.body.decoded, "24時間有効"
    end
  end

  test "the note to a registered address has no token: only where to sign in and where to reset the password" do
    mail = RegistrationsMailer.already_registered(user)

    assert_equal [ user.email_address ], mail.to
    assert_equal "Freemon すでにアカウントがあります", mail.subject
    [ mail.text_part, mail.html_part ].each do |part|
      assert_includes part.body.decoded, "http://example.com/session/new"
      assert_includes part.body.decoded, "http://example.com/passwords/new"
      assert_no_match %r{email_verification|/passwords/[^n]}, part.body.decoded
    end
  end

  test "both emails exist in every language of the interface, and are in their reader's" do
    I18n.available_locales.each do |locale|
      user.update!(locale: locale.to_s)

      %i[verify already_registered].each do |name|
        mail = I18n.with_locale(locale == :ja ? :en : :ja) { RegistrationsMailer.public_send(name, user) }

        assert_equal I18n.t("registrations_mailer.#{name}.subject", locale: locale), mail.subject
        [ mail.text_part, mail.html_part ].each do |part|
          body = CGI.unescapeHTML(part.body.decoded)
          assert_includes body, I18n.t("registrations_mailer.#{name}.intro", locale: locale)
          assert_includes body, I18n.t("registrations_mailer.#{name}.ignore", locale: locale)
        end
      end
    end
  end

  test "an email sent later by the queue is still in its reader's language" do
    user.update!(locale: "en")

    perform_enqueued_jobs { I18n.with_locale(:ja) { RegistrationsMailer.verify(user).deliver_later } }

    assert_equal "Confirm your email address for Freemon", ActionMailer::Base.deliveries.last.subject
  end
end
