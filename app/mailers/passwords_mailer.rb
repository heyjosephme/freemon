# frozen_string_literal: true

class PasswordsMailer < ApplicationMailer
  def reset(user)
    @user = user
    mail subject: "Freemon パスワードの再設定", to: user.email_address
  end
end
