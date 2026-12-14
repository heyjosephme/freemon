# frozen_string_literal: true

class Views::Sessions::New < Views::Base
  def initialize(email_address: nil)
    @email_address = email_address
  end

  def view_template
    render SignInCard.new(title: "ログイン (Sign in)") do
      form_with(url: session_path, class: "space-y-4") do |f|
        div do
          f.label :email_address, "メールアドレス (Email)", class: LABEL
          f.email_field :email_address, value: @email_address, required: true, autofocus: true, autocomplete: "username",
                                        class: "block w-full #{INPUT}"
        end
        div do
          f.label :password, "パスワード (Password)", class: LABEL
          f.password_field :password, required: true, autocomplete: "current-password", maxlength: User::PASSWORD_LENGTH.max,
                                      class: "block w-full #{INPUT}"
        end
        f.submit "ログイン", class: "w-full #{Button.classes}"
      end
      p(class: "mt-6 flex flex-wrap justify-between gap-2 text-sm") do
        a(href: new_password_path, class: LINK) { "パスワードをお忘れですか？" }
        a(href: sign_up_path, class: LINK) { "アカウントを作成" } if Freemon::Mode.open_signup?
      end
    end
  end
end
