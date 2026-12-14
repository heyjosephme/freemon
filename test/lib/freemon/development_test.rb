# frozen_string_literal: true

require "test_helper"

# db/seeds.rb in development: a user to sign in as, with a book of sample data.
class Freemon::DevelopmentTest < ActiveSupport::TestCase
  test "the seeds make a developer who can sign in, with a book of sample data, once" do
    in_development { load Rails.root.join("db/seeds.rb") }

    developer = User.authenticate_by(email_address: "dev@example.com", password: "password-for-development")
    assert_equal User.sole, developer
    assert_equal 2, developer.books.sole.fiscal_years.count
    assert developer.books.sole.revenues.exists?

    assert_no_changes -> { [ User.count, Book.count, Revenue.count ] } do
      in_development { load Rails.root.join("db/seeds.rb") }
    end
  end

  test "a development database from before books is handed to the developer" do
    Freemon::Personal.ensure_owner! # as the books migration leaves it: a placeholder owner nobody can sign in as
    migrated = Book.sole
    migrated.fiscal_years.create!(year: 2099)

    in_development { load Rails.root.join("db/seeds.rb") }

    assert_equal "dev@example.com", User.sole.email_address
    assert_equal [ migrated ], User.sole.books.to_a # the same book, with what was in it
    assert_equal [ 2099 ], migrated.fiscal_years.pluck(:year)
  end

  private

  def in_development(&)
    Rails.env = "development"
    capture_io(&)
  ensure
    Rails.env = "test"
  end
end
