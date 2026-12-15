# frozen_string_literal: true

# http://localhost:3000/rails/mailers/account_mailer (development only): what
# a change of address sends, for the first user as if they had asked for one.
# Nothing is saved, so the link in the preview leads nowhere.
class AccountMailerPreview < ActionMailer::Preview
  def confirm_email_change
    AccountMailer.confirm_email_change(user_changing_address)
  end

  def address_in_use
    AccountMailer.address_in_use(User.take)
  end

  def email_change_requested
    AccountMailer.email_change_requested(user_changing_address)
  end

  private

  def user_changing_address
    User.take.tap { |user| user.unconfirmed_email_address = "new-address@example.com" }
  end
end
