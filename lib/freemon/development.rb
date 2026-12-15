# frozen_string_literal: true

module Freemon
  # The user db/seeds.rb makes in development, where signing in is required
  # so that the real flow gets exercised. Never used anywhere else.
  module Development
    EMAIL = "dev@example.com"
    PASSWORD = "password-for-development"

    module_function

    # A development database from before books was moved into the book of a
    # placeholder owner nobody can sign in as; that user becomes the developer.
    def adopt_or_create_user
      user = User.find_by(email_address: Freemon::Personal::OWNER_EMAIL) || User.new
      user.update!(email_address: EMAIL, password: PASSWORD, verified_at: user.verified_at || Time.current)
      user
    end
  end
end
