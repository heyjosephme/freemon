# frozen_string_literal: true

require "test_helper"

class AccountMailerTest < ActionMailer::TestCase
  setup { user.update!(unconfirmed_email_address: "hanako@example.com") }

  test "the link goes to the new address and finds the user again" do
    mail = AccountMailer.confirm_email_change(user)

    assert_equal [ "hanako@example.com" ], mail.to
    assert_equal "Freemon メールアドレスの変更の確認", mail.subject

    [ mail.text_part, mail.html_part ].each do |part|
      token = part.body.decoded[%r{/account/email/([^/"\s]+)}, 1]
      assert_equal user, User.find_by_token_for(:email_change, CGI.unescape(token))
      assert_includes part.body.decoded, "hanako@example.com"
      assert_includes part.body.decoded, "24時間有効"
      assert_not_includes part.body.decoded, user.email_address # the new address isn't told the old one
    end
  end

  test "the notice goes to the old address, names the new one and carries no link that confirms anything" do
    mail = AccountMailer.email_change_requested(user)

    assert_equal [ user.email_address ], mail.to
    assert_equal "Freemon メールアドレスの変更が申し込まれました", mail.subject
    [ mail.text_part, mail.html_part ].each do |part|
      assert_includes part.body.decoded, "hanako@example.com"
      assert_includes part.body.decoded, "http://example.com/account"
      assert_no_match %r{/account/email/}, part.body.decoded
    end
  end

  test "the notice to the owner of an address someone tried to take is short, in their language, and has no link" do
    owner = create_user(email_address: "owner@example.com")
    owner.update!(locale: "en")

    mail = I18n.with_locale(:ja) { AccountMailer.address_in_use(owner) }

    assert_equal [ "owner@example.com" ], mail.to
    assert_equal "Someone tried to use your email address on another Freemon account", mail.subject
    [ mail.text_part, mail.html_part ].each do |part|
      body = CGI.unescapeHTML(part.body.decoded)
      assert_includes body, "Someone tried to change the email address of another Freemon account to this one."
      assert_includes body, "Nothing about your account has changed."
      assert_includes body, "If this wasn't you, you can ignore this email."
      assert_no_match(/https?:|<a\b|hanako@example\.com|#{Regexp.escape(user.email_address)}/, body)
    end
  end

  test "the emails exist in every language of the interface, and are in their reader's" do
    I18n.available_locales.each do |locale|
      user.update!(locale: locale.to_s)

      %i[confirm_email_change email_change_requested address_in_use].each do |name|
        mail = I18n.with_locale(locale == :ja ? :en : :ja) { AccountMailer.public_send(name, user) }

        assert_equal I18n.t("account_mailer.#{name}.subject", locale: locale), mail.subject
        [ mail.text_part, mail.html_part ].each do |part|
          body = CGI.unescapeHTML(part.body.decoded)
          assert_includes body, I18n.t("account_mailer.#{name}.intro", locale: locale, email_address: "hanako@example.com")
          assert_no_match(/translation[ _]missing/i, body)
        end
      end
    end
  end

  test "an email sent later by the queue is still in its reader's language" do
    user.update!(locale: "en")

    perform_enqueued_jobs { I18n.with_locale(:ja) { AccountMailer.confirm_email_change(user).deliver_later } }

    assert_equal "Confirm your new email address for Freemon", ActionMailer::Base.deliveries.last.subject
  end
end
