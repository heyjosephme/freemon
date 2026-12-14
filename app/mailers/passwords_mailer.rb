# frozen_string_literal: true

class PasswordsMailer < ApplicationMailer
  def reset(user)
    @user = user
    # In the reader's language, not that of whoever asked for the reset.
    I18n.with_locale(user.locale) do
      mail subject: t("passwords_mailer.reset.subject"), to: user.email_address
    end
  end
end
