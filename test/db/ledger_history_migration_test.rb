# frozen_string_literal: true

require "test_helper"
require "open3"

# CreateLedgerVersions on a database that already has books: three years of
# sales and expenses, an asset of each kind, 消費税 accrued and paid, a manual
# entry. The probe migrates the dump in a scratch database and reports what
# the migration left and what the app then makes of it.
#
# What it must do: number every entry in the 仕訳帳's order, give each one
# baseline that says what the entry said, change no entry and no line, and
# leave the history such that today's code finds nothing to add until
# something really changes.
class LedgerHistoryMigrationTest < ActiveSupport::TestCase
  PROBE = "test/support/ledger_history/migration_probe.rb"
  DUMP = "books_migration/before_20261213070000.sql"
  ENTRIES = 159 # 42 sales and their collections, 60 payments, 10 depreciations, 4 of 消費税, a manual entry

  # One migration for the whole file: the probe boots Rails.
  setup { @result = (@@result ||= migrated) }

  test "every entry is numbered in the 仕訳帳's order, and the book counts on from there" do
    assert_equal({ "1" => (1..ENTRIES).to_a }, @result.dig("migrated", "numbers"))
    assert_equal [ [ 1, ENTRIES + 1 ] ], @result.dig("migrated", "next_numbers")
    assert_equal 0, @result.dig("migrated", "entered"), "nothing recorded when these were entered, so no 入力日 is made up"
  end

  test "each entry has one baseline, which says what the entry said before the migration" do
    assert_equal [ [ [ 1, "baseline" ], ENTRIES ] ], @result.dig("migrated", "events")
    assert @result.dig("migrated", "baselines_say_what_the_entries_said")
    assert @result.dig("migrated", "sources_kept"), "and names the record the entry belongs to"
    assert @result.dig("migrated", "without_user_or_cause")
  end

  test "every row that was there is the same row" do
    assert_equal @result.dig("before", "entries"), @result.dig("migrated", "entries")
    assert_equal @result.dig("before", "lines"), @result.dig("migrated", "lines")
    assert_equal [ ENTRIES, 368 ], [ @result.dig("before", "entries").size, @result.dig("before", "lines").size ]
    assert_equal [ 0, [ "ok" ] ], @result["migrated"].values_at("foreign_key_violations", "integrity")
  end

  # AddAccountsToLedgerHistory, on the same books.
  test "each account has one baseline under its id, saying its code, name and type, and no account moved" do
    accounts = @result.dig("migrated", "accounts")
    types = %w[asset liability equity revenue expense]

    assert_equal @result.dig("before", "accounts"), accounts
    assert_equal 25, accounts.size # the chart of accounts (24, with those earlier migrations added) and the bank account's own
    assert_equal accounts.map { |id, book_id, code, name, _english, type, *| [ id, book_id, 1, "baseline", code, name, types.fetch(type) ] },
                 @result.dig("migrated", "account_versions")
    assert_includes @result.dig("migrated", "account_versions"), [ accounts.find { |account| account[2] == "102-1" }.first, 1, 1, "baseline", "102-1", "普通預金（サンプル銀行）", "asset" ]
  end

  test "the triggers are in place, and the app finds the journal and the history in agreement" do
    assert_equal Freemon::LedgerGuard::TRIGGERS.keys.sort, @result.dig("migrated", "triggers")
    assert_empty @result.dig("migrated", "inconsistencies")
  end

  test "posting every record again adds nothing to the history" do
    assert_equal({ "versions" => ENTRIES, "entries_as_migrated" => true, "lines_as_migrated" => true }, @result["reposted"])
  end

  test "the first real correction is a second version beside the baseline, and a new entry takes the next number" do
    corrected = @result["corrected"]

    assert_equal [ [ 1, "baseline", nil ], [ 2, "corrected", "Expense" ] ], corrected["of_the_entry"]
    assert corrected["baseline_still"], "no baseline was touched"
    assert_equal [ ENTRIES + 1, true ], corrected["new_entry"] # numbered on, with its 入力日
    assert_empty corrected["inconsistencies"]
  end

  private

  def migrated
    Dir.mktmpdir do |dir|
      environment = { "RAILS_ENV" => "test", "DATABASE_URL" => "sqlite3:#{File.join(dir, "history.sqlite3")}" }
      output, errors, status = Open3.capture3(environment, "bin/rails", "runner", PROBE, file_fixture(DUMP).to_s, chdir: Rails.root.to_s)
      assert status.success?, "the probe failed:\n#{errors}"
      JSON.parse(output)
    end
  end
end
