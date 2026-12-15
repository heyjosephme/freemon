# frozen_string_literal: true

# http://localhost:3000/rails/mailers/registrations_mailer (development only):
# what sign-up sends where the instance has mail, for the first user.
class RegistrationsMailerPreview < ActionMailer::Preview
  def verify
    RegistrationsMailer.verify(User.take)
  end

  def already_registered
    RegistrationsMailer.already_registered(User.take)
  end
end
