ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
require_relative "support/sign_in_helper"

# Receipt extraction is the only code that calls an outside service. Tests use
# stand-in providers; dropping the key makes sure a key exported in the shell
# can't switch the real one on.
ENV.delete("FREEMON_ANTHROPIC_API_KEY")

# Tests run as an instance without mail (as when SMTP_ADDRESS isn't set),
# whatever the shell exports; a test of the other branch calls `turn_mail_on`.
Rails.configuration.x.mail = false

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    PASSWORD = "correct horse battery staple"

    teardown { Rails.configuration.x.mail = false }

    # Whatever a test did to the books, every journal entry is what its latest
    # version in the history says (LedgerHistory.inconsistencies), so a way of
    # writing an entry that leaves no version fails the test that uses it. A
    # test that goes around the history on purpose says `journal_tampered_with`.
    teardown :assert_journal_matches_its_history

    def journal_tampered_with = @journal_tampered_with = true

    def assert_journal_matches_its_history
      return if @journal_tampered_with || !(JournalEntry.exists? || LedgerVersion.exists?)

      Book.find_each do |book|
        assert_empty LedgerHistory.inconsistencies(book), "book #{book.id}: the journal and its history disagree"
      end
    end

    # The instance sends mail (Freemon::Mail.enabled?), until the test ends.
    def turn_mail_on = Rails.configuration.x.mail = true

    # Verified, as someone who has been using the app is; `verified: false` is
    # someone who signed up and hasn't opened the link yet.
    def create_user(email_address: "user-#{SecureRandom.hex(4)}@example.com", password: PASSWORD, verified: true)
      User.create!(email_address: email_address, password: password, verified_at: (Time.current if verified))
    end

    # A new book with its chart of accounts, for a new user unless one is given.
    def create_book(user: create_user, name: "テスト帳簿")
      user.books.create!(name: name)
    end

    # The book most tests keep their records in, and the person it belongs to.
    # Request and system tests sign that person in with `sign_in`. The book is
    # made with the user, so it is the one they see when they sign in.
    def book = @book ||= create_book

    def user = book.user
  end
end
