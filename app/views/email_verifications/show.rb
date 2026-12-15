# frozen_string_literal: true

# "Check your inbox": where sign-up ends, and the sign-in of someone whose
# address isn't confirmed yet. It reads the same whatever mail the address was
# sent, so it doesn't say whether the address was registered before.
class Views::EmailVerifications::Show < Views::Base
  def initialize(email_address:)
    @email_address = email_address
  end

  def view_template
    render SignInCard.new(title: t(".title")) do
      p(class: "mb-4 text-sm text-ink") { t(".sent", email_address: @email_address) }
      p(class: "mb-4 text-sm text-muted") { t(".not_arrived") }
      form_with(url: email_verification_path) do |f|
        f.submit t(".resend"), class: "w-full #{Button.classes(variant: :secondary)}"
      end
      p(class: "mt-6 text-sm") { a(href: new_session_path, class: LINK) { t(".back_to_sign_in") } }
    end
  end
end
