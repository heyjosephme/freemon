# frozen_string_literal: true

# What a change of email address sends (the account page, where the instance
# has mail): the link that confirms it, to the new address, and a note that it
# was asked for, to the old one. Both in the user's language.
class AccountMailer < ApplicationMailer
  def confirm_email_change(user)
    @user = user
    I18n.with_locale(user.locale) do
      mail subject: t("account_mailer.confirm_email_change.subject"), to: user.unconfirmed_email_address
    end
  end

  def email_change_requested(user)
    @user = user
    I18n.with_locale(user.locale) do
      mail subject: t("account_mailer.email_change_requested.subject"), to: user.email_address
    end
  end
end
