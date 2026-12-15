# frozen_string_literal: true

class PasswordsMailer < ApplicationMailer
  def reset(user)
    @user = user
    @url = edit_password_url(user.password_reset_token) # one link, the same in the button, under it and in the text part
    # In the reader's language, not that of whoever asked for the reset.
    I18n.with_locale(user.locale) do
      mail subject: t("passwords_mailer.reset.subject"), to: user.email_address
    end
  end
end
