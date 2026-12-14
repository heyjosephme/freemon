# frozen_string_literal: true

class Views::Registrations::New < Views::Base
  def initialize(user:)
    @user = user
  end

  def view_template
    render SignInCard.new(title: "アカウント作成 (Sign up)") do
      form_with(url: sign_up_path, class: "space-y-4") do |f|
        div do
          f.label :email_address, "メールアドレス (Email)", class: LABEL
          f.email_field :email_address, value: @user.email_address, required: true, autofocus: true, autocomplete: "username",
                                        class: "block w-full #{INPUT}"
          errors_for :email_address
        end
        div do
          f.label :password, "パスワード (Password)", class: LABEL
          f.password_field :password, required: true, autocomplete: "new-password",
                                      minlength: User::PASSWORD_LENGTH.min, maxlength: User::PASSWORD_LENGTH.max, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { "#{User::PASSWORD_LENGTH.min}文字以上" }
          errors_for :password
        end
        div do
          f.label :password_confirmation, "もう一度入力 (Confirm)", class: LABEL
          f.password_field :password_confirmation, required: true, autocomplete: "new-password",
                                                   maxlength: User::PASSWORD_LENGTH.max, class: "block w-full #{INPUT}"
          errors_for :password_confirmation
        end
        f.submit "アカウントを作成", class: "w-full #{Button.classes}"
      end
      p(class: "mt-6 text-sm") { a(href: new_session_path, class: LINK) { "すでにアカウントをお持ちの方はログイン" } }
    end
  end

  private

  def errors_for(attribute)
    @user.errors[attribute].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
  end
end
