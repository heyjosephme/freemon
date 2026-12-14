ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "support/sign_in_helper"

# Receipt extraction is the only code that calls an outside service. Tests use
# stand-in providers; dropping the key makes sure a key exported in the shell
# can't switch the real one on.
ENV.delete("FREEMON_ANTHROPIC_API_KEY")

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    PASSWORD = "correct horse battery staple"

    def create_user(email_address: "user-#{SecureRandom.hex(4)}@example.com", password: PASSWORD)
      User.create!(email_address: email_address, password: password)
    end

    # A new book with its chart of accounts, for a new user unless one is given.
    def create_book(user: create_user, name: "テスト帳簿")
      user.books.create!(name: name)
    end

    # The person most tests act as, and the book their records go in. Request
    # and system tests sign them in with `sign_in`.
    def user = @user ||= create_user

    def book = @book ||= create_book(user: user)
  end
end
