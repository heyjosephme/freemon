# frozen_string_literal: true

# What the link in the verification mail opens: one button. Opening the page
# changes nothing, so a program that follows the links of a mail to scan them
# verifies nobody; the button does it.
class Views::EmailVerifications::Confirm < Views::Base
  def initialize(email_address:, token:)
    @email_address = email_address
    @token = token
  end

  def view_template
    render SignInCard.new(title: t(".title")) do
      p(class: "mb-4 text-sm text-ink") { t(".intro", email_address: @email_address) }
      form_with(url: verify_email_path(@token)) do |f|
        f.submit t(".submit"), autofocus: true, class: "w-full #{Button.classes}"
      end
    end
  end
end
