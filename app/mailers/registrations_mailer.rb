# frozen_string_literal: true

# What sign-up sends where the instance has mail (Freemon::Mail): the link
# that confirms a new address, or, to an address that is registered already, a
# note saying so. Both in their reader's language.
class RegistrationsMailer < ApplicationMailer
  def verify(user)
    @user = user
    @url = verify_email_url(user.generate_token_for(:email_verification)) # one link for every place the mail shows it
    I18n.with_locale(user.locale) do
      mail subject: t("registrations_mailer.verify.subject"), to: user.email_address
    end
  end

  def already_registered(user)
    I18n.with_locale(user.locale) do
      mail subject: t("registrations_mailer.already_registered.subject"), to: user.email_address
    end
  end
end
