# frozen_string_literal: true

require "test_helper"

# Every mail with something to do shows it the same way. The HTML part has one
# button and, under it, "if the button doesn't work, open this link" with the
# address written out as text; the text part has the bare address. All three
# are the same address.
class MailButtonTest < ActionMailer::TestCase
  setup { user.update!(unconfirmed_email_address: "hanako@example.com") }

  MAILS = {
    "the password reset" => [ ->(user) { PasswordsMailer.reset(user) }, "passwords_mailer.reset.link", %r{/passwords/[^/]+/edit\z} ],
    "the verification" => [ ->(user) { RegistrationsMailer.verify(user) }, "registrations_mailer.verify.link", %r{/email_verification/[^/]+\z} ],
    "the note to a registered address" => [ ->(user) { RegistrationsMailer.already_registered(user) },
                                            "registrations_mailer.already_registered.sign_in", %r{/session/new\z} ],
    "the confirmation of a new address" => [ ->(user) { AccountMailer.confirm_email_change(user) },
                                             "account_mailer.confirm_email_change.link", %r{/account/email/[^/]+\z} ],
    "the notice of a change of address" => [ ->(user) { AccountMailer.email_change_requested(user) },
                                             "account_mailer.email_change_requested.account", %r{/account\z} ]
  }.freeze

  MAILS.each do |name, (build, label, path)|
    test "#{name} has one button, the same link written out under it, and the bare link in its text part" do
      I18n.available_locales.each do |locale|
        user.update!(locale: locale.to_s)
        mail = build.(user)
        html = Nokogiri::HTML5(mail.html_part.body.decoded)

        button = html.css("a").select { |link| link["style"].to_s.include?("background-color") }.sole
        assert_equal I18n.t(label, locale: locale), button.text
        assert_match path, button["href"]
        assert_includes button["style"], "background-color: #0F2E2B" # Ink Green, from the design tokens

        fallback = button.ancestors("p").first.next_element
        assert_equal "p", fallback.name
        assert_empty fallback.css("a") # written out, not another link
        assert_equal [ I18n.t("mailers.button.fallback", locale: locale), button["href"] ], fallback.text.split("\n").map(&:strip).compact_blank

        text = mail.text_part.body.decoded
        assert_equal 1, text.scan(button["href"]).size
        assert_includes text.lines.map(&:strip), button["href"] # on a line of its own
        assert_not_includes text, I18n.t("mailers.button.fallback", locale: locale)
        assert_no_match(/translation[ _]missing/i, mail.html_part.body.decoded + text)
      end
    end
  end

  test "a link with a token still finds its user from the button, the written-out link and the text part alike" do
    waiting = create_user(verified: false)
    mail = RegistrationsMailer.verify(waiting)

    links = mail.html_part.body.decoded.scan(%r{/email_verification/([^/"\s<]+)}).flatten + mail.text_part.body.decoded.scan(%r{/email_verification/(\S+)}).flatten
    assert_equal 3, links.size
    assert_equal 1, links.uniq.size
    assert_equal waiting, User.find_by_token_for(:email_verification, CGI.unescape(links.first))
  end

  test "the notice to the owner of an address has nothing to do, and so no button" do
    html = AccountMailer.address_in_use(user).html_part.body.decoded

    assert_no_match(/<a\b/, html)
    assert_not_includes html, I18n.t("mailers.button.fallback")
  end
end
