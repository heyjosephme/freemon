# frozen_string_literal: true

class Views::Passwords::Edit < Views::Base
  def initialize(user:, token:)
    @user = user
    @token = token
  end

  def view_template
    render SignInCard.new(title: t(".title")) do
      form_with(url: password_path(@token), method: :put, class: "space-y-4") do |f|
        div do
          f.label :password, t(".password"), class: LABEL
          f.password_field :password, required: true, autofocus: true, autocomplete: "new-password",
                                      minlength: User::PASSWORD_LENGTH.min, maxlength: User::PASSWORD_LENGTH.max, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { t(".password_hint", count: User::PASSWORD_LENGTH.min) }
          errors_for :password
        end
        div do
          f.label :password_confirmation, t(".password_confirmation"), class: LABEL
          f.password_field :password_confirmation, required: true, autocomplete: "new-password",
                                                   maxlength: User::PASSWORD_LENGTH.max, class: "block w-full #{INPUT}"
          errors_for :password_confirmation
        end
        f.submit t(".submit"), class: "w-full #{Button.classes}"
      end
    end
  end

  private

  def errors_for(attribute)
    @user.errors[attribute].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
  end
end
