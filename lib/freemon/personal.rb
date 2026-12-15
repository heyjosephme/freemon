# frozen_string_literal: true

module Freemon
  # The personal instance (bin/freemon): one person's real books on their own
  # machine, with no login screen. Its database has exactly one user, the
  # owner, whom the app signs in by itself. The owner is made by the migration
  # that introduced books (for a database that already had data) or by
  # `freemon:ensure_owner` (for a new one), which the launcher runs.
  module Personal
    # A placeholder: nobody signs in with it, and no mail is sent to it.
    OWNER_EMAIL = "owner@freemon.localhost"

    module_function

    # The one user of this database. Nil when there are none or several: then
    # nobody is signed in automatically, and the login screen appears instead.
    def owner
      users = User.limit(2).to_a
      users.first if users.one?
    end

    # The owner and their first book, for a database nobody has used yet.
    # Does nothing once any user exists.
    def ensure_owner!
      return if User.exists?

      User.transaction do
        User.create!(email_address: OWNER_EMAIL, password: SecureRandom.base58(32), verified_at: Time.current).tap do |user|
          user.books.create!(name: Book.default_name)
        end
      end
    end
  end
end
