# frozen_string_literal: true

class Views::Passwords::New < Views::Base
  def view_template
    render SignInCard.new(title: t(".title")) do
      p(class: "mb-4 text-sm text-muted") { t(".intro") }
      form_with(url: passwords_path, class: "space-y-4") do |f|
        div do
          f.label :email_address, t(".email_address"), class: LABEL
          f.email_field :email_address, required: true, autofocus: true, autocomplete: "username", class: "block w-full #{INPUT}"
        end
        f.submit t(".submit"), class: "w-full #{Button.classes}"
      end
      p(class: "mt-6 text-sm") { a(href: new_session_path, class: LINK) { t(".back_to_sign_in") } }
    end
  end
end
