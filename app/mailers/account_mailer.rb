# frozen_string_literal: true

# What a change of email address sends (the account page, where the instance
# has mail): the link that confirms it, to the new address, and a note that it
# was asked for, to the old one. Both in the user's language. When the new
# address is another account's, that account's owner gets a short notice in
# their own language instead of the link, which is never sent.
class AccountMailer < ApplicationMailer
  def confirm_email_change(user)
    @user = user
    @url = email_change_url(user.generate_token_for(:email_change)) # one link for every place the mail shows it
    I18n.with_locale(user.locale) do
      mail subject: t("account_mailer.confirm_email_change.subject"), to: user.unconfirmed_email_address
    end
  end

  # To the owner of an address that someone tried to move another account to.
  # It says nothing about who, and carries no link: there is nothing to do.
  def address_in_use(owner)
    I18n.with_locale(owner.locale) do
      mail subject: t("account_mailer.address_in_use.subject"), to: owner.email_address
    end
  end

  def email_change_requested(user)
    @user = user
    I18n.with_locale(user.locale) do
      mail subject: t("account_mailer.email_change_requested.subject"), to: user.email_address
    end
  end
end
