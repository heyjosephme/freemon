# frozen_string_literal: true

# http://localhost:3000/rails/mailers/passwords_mailer/reset (development only):
# the reset email for the first user, with a link that works.
class PasswordsMailerPreview < ActionMailer::Preview
  def reset
    PasswordsMailer.reset(User.take)
  end
end
