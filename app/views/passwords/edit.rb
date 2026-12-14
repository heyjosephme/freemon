# frozen_string_literal: true

class Views::Passwords::Edit < Views::Base
  def initialize(user:, token:)
    @user = user
    @token = token
  end

  def view_template
    render SignInCard.new(title: "新しいパスワード (New password)") do
      form_with(url: password_path(@token), method: :put, class: "space-y-4") do |f|
        div do
          f.label :password, "新しいパスワード (New password)", class: LABEL
          f.password_field :password, required: true, autofocus: true, autocomplete: "new-password",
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
        f.submit "パスワードを変更", class: "w-full #{Button.classes}"
      end
    end
  end

  private

  def errors_for(attribute)
    @user.errors[attribute].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
  end
end
