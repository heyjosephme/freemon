# frozen_string_literal: true

require "test_helper"

class Freemon::PersonalTest < ActiveSupport::TestCase
  test "a new instance gets its owner and a first book, once" do
    assert_difference -> { User.count } => 1, -> { Book.count } => 1 do
      Freemon::Personal.ensure_owner!
    end
    owner = User.sole
    assert_equal "owner@freemon.localhost", owner.email_address
    assert owner.verified? # nothing is ever sent to the placeholder address
    assert_equal ChartOfAccounts::DEFAULTS.size, owner.books.sole.accounts.count

    assert_no_changes -> { [ User.count, Book.count ] } do
      Freemon::Personal.ensure_owner!
    end
  end

  test "an instance that already has a user is left alone" do
    create_user

    assert_no_changes -> { [ User.count, Book.count ] } do
      Freemon::Personal.ensure_owner!
    end
  end

  test "the owner is the one user, and nobody when there are none or several" do
    assert_nil Freemon::Personal.owner

    owner = create_user
    assert_equal owner, Freemon::Personal.owner

    create_user
    assert_nil Freemon::Personal.owner
  end
end
