# frozen_string_literal: true

class Views::Sessions::New < Views::Base
  def initialize(email_address: nil)
    @email_address = email_address
  end

  def view_template
    render SignInCard.new(title: t(".title")) do
      form_with(url: session_path, class: "space-y-4") do |f|
        div do
          f.label :email_address, t(".email_address"), class: LABEL
          f.email_field :email_address, value: @email_address, required: true, autofocus: true, autocomplete: "username",
                                        class: "block w-full #{INPUT}"
        end
        div do
          f.label :password, t(".password"), class: LABEL
          f.password_field :password, required: true, autocomplete: "current-password", maxlength: User::PASSWORD_LENGTH.max,
                                      class: "block w-full #{INPUT}"
        end
        f.submit t(".submit"), class: "w-full #{Button.classes}"
      end
      p(class: "mt-6 flex flex-wrap justify-between gap-2 text-sm") do
        a(href: new_password_path, class: LINK) { t(".forgot_password") }
        a(href: sign_up_path, class: LINK) { t(".sign_up") } if Freemon::Mode.open_signup?
      end
    end
  end
end
