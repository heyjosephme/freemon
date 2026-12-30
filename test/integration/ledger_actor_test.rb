# frozen_string_literal: true

require "test_helper"

# Who a version is put down to: the person signed in for the request that
# made it, and nobody once that request is over.
class LedgerActorTest < ActionDispatch::IntegrationTest
  class ActorNotingJob < ApplicationJob
    cattr_accessor :seen, default: []

    def perform = seen << LedgerHistory.actor
  end

  setup do
    sign_in
    @fiscal_year = book.fiscal_years.create!(year: 2028)
  end

  test "an entry made in a request is recorded as the signed-in user's" do
    post fiscal_year_expenses_path(@fiscal_year), params: { expense: { description: "設備", amount: 10_000, date: "2028-01-31", category: "other" } }

    version = book.ledger_versions.of_entries.sole
    assert_equal [ "created", user.id, "Expense", "created" ], [ version.event, version.user_id, version.trigger_type, version.trigger_event ]
  end

  test "the name is gone when the request is over, whether it worked, was refused or failed" do
    get fiscal_year_path(@fiscal_year)
    assert_nil LedgerHistory.actor
    post fiscal_year_expenses_path(@fiscal_year), params: { expense: { description: "", amount: 0 } }
    assert_response :unprocessable_entity
    assert_nil LedgerHistory.actor
    get fiscal_year_path(create_book.fiscal_years.create!(year: 2028))
    assert_response :not_found
    assert_nil LedgerHistory.actor

    @fiscal_year.expenses.create!(description: "タスクから", amount: 1_000, date: Date.new(2028, 2, 1))
    assert_nil book.ledger_versions.of_entries.order(:id).last.user_id, "written outside a request: nobody's"
  end

  test "someone else's request doesn't inherit it" do
    post fiscal_year_expenses_path(@fiscal_year), params: { expense: { description: "設備", amount: 10_000, date: "2028-01-31", category: "other" } }
    other = create_user
    theirs = create_book(user: other).fiscal_years.create!(year: 2028)

    sign_in other
    post fiscal_year_expenses_path(theirs), params: { expense: { description: "設備", amount: 10_000, date: "2028-01-31", category: "other" } }

    assert_equal [ other.id ], theirs.book.ledger_versions.of_entries.pluck(:user_id)
    assert_equal [ user.id ], book.ledger_versions.of_entries.pluck(:user_id)
  end

  test "a job doesn't see it, even one started while it was set" do
    LedgerHistory.actor = user
    ActorNotingJob.seen.clear

    perform_enqueued_jobs { ActorNotingJob.perform_later }

    assert_equal [ nil ], ActorNotingJob.seen
  ensure
    LedgerHistory.actor = nil
  end
end
