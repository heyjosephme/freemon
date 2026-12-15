# frozen_string_literal: true

# What the link sent to a new address opens: one button. Opening the page
# changes nothing (programs that scan mail open links); the button does it.
class Views::EmailChanges::Show < Views::Base
  def initialize(email_address:, token:)
    @email_address = email_address
    @token = token
  end

  def view_template
    render SignInCard.new(title: t(".title")) do
      p(class: "mb-4 text-sm text-ink") { t(".intro", email_address: @email_address) }
      form_with(url: email_change_path(@token)) do |f|
        f.submit t(".submit"), autofocus: true, class: "w-full #{Button.classes}"
      end
    end
  end
end
