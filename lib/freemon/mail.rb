# frozen_string_literal: true

module Freemon
  # Whether this instance can send mail: a hosted instance started with
  # SMTP_ADDRESS (read once, in config/application.rb; the SMTP settings
  # themselves are in config/environments/production.rb). The one switch for
  # everything that needs mail:
  #
  #   on   sign-up confirms the address by a link before letting anyone in,
  #        and a forgotten password is reset by mail.
  #   off  sign-up signs in directly, and a forgotten password is the
  #        administrator's to reset (bin/rails users:reset_password).
  #
  # The personal instance and the demo never send mail, whatever is set.
  module Mail
    module_function

    def enabled? = Mode.hosted? && Rails.configuration.x.mail == true

    # Said once at boot: without mail nobody's address is checked, so open
    # sign-up takes any address from anyone.
    def open_signup_warning
      return unless Mode.open_signup? && !enabled?

      "Freemon: sign-up is open (OPEN_SIGNUP) but mail is not configured (SMTP_ADDRESS is not set). " \
        "Addresses are not verified: anyone can register with any email address, including someone else's, " \
        "and nobody can reset a forgotten password by themselves."
    end
  end
end
