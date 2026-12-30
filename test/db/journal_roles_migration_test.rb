# frozen_string_literal: true

require "test_helper"
require "open3"

# AddRoleToJournalEntries on a database that already has books: three years
# of sales and expenses, an asset of each kind, 消費税 accrued and paid, a
# manual entry. The probe migrates the dump in a scratch database, after
# adding two entries no role fits, and then posts every record again.
#
# What it must do: give every generated entry its role, change nothing else,
# and leave the journal such that today's JournalEntrySync finds every entry
# already right, so the first save after the update rewrites nothing.
class JournalRolesMigrationTest < ActiveSupport::TestCase
  PROBE = "test/support/journal_roles_migration/probe.rb"
  DUMP = "books_migration/before_20261213070000.sql"

  # One migration for the whole file: the probe boots Rails.
  setup { @result = (@@result ||= migrated) }

  test "every generated entry gets its role, and a manual entry none" do
    # 42 sales, each with the collection AddMoneyAccountsAndCollections gave it; 60 expenses and asset
    # purchases with 10 year-end depreciations; two years' 消費税 accrued and paid; one manual entry.
    # The two the probe added are the Expense and the Revenue without a role.
    assert_equal [ [ nil, nil, 1 ], [ "Expense", nil, 1 ], [ "Expense", "depreciation", 10 ], [ "Expense", "payment", 60 ],
                   [ "FiscalYear", "consumption_tax_accrual", 2 ], [ "FiscalYear", "consumption_tax_payment", 2 ],
                   [ "Revenue", nil, 1 ], [ "Revenue", "collection", 42 ], [ "Revenue", "sale", 42 ] ], @result.dig("migrated", "counts")
    assert @result.dig("migrated", "depreciation_years_match"), "each depreciation is named after the year it is dated in"
  end

  test "an entry no role fits is left as it was: the copy of an entry that has the role, and one that is neither a sale nor a collection" do
    roles = @result.dig("migrated", "roles")

    assert_nil roles.fetch(@result["duplicate"].to_s)
    assert_nil roles.fetch(@result["stray"].to_s)
    assert_equal 3, roles.values.count(nil) # those two and the manual entry
  end

  test "every row that was there is the same row" do
    assert_equal @result.dig("before", "entries"), @result.dig("migrated", "entries")
    assert_equal @result.dig("before", "lines"), @result.dig("migrated", "lines")
    assert_equal [ 161, 372 ], [ @result.dig("before", "entries").size, @result.dig("before", "lines").size ]
    assert_equal [ 0, [ "ok" ] ], @result["migrated"].values_at("foreign_key_violations", "integrity")
  end

  test "posting everything again rewrites nothing: only the two entries no role fits go" do
    reposted = @result["reposted"]

    assert_equal @result.values_at("duplicate", "stray"), reposted["gone_or_changed_entries"]
    assert_equal 4, reposted["gone_or_changed_lines"] # their two lines each
    assert_empty reposted["new_or_changed_entries"]
    assert_equal 0, reposted["new_or_changed_lines"]
    assert_empty reposted["roles_changed"]
  end

  private

  def migrated
    Dir.mktmpdir do |dir|
      environment = { "RAILS_ENV" => "test", "DATABASE_URL" => "sqlite3:#{File.join(dir, "roles.sqlite3")}" }
      output, errors, status = Open3.capture3(environment, "bin/rails", "runner", PROBE, file_fixture(DUMP).to_s, chdir: Rails.root.to_s)
      assert status.success?, "the probe failed:\n#{errors}"
      JSON.parse(output)
    end
  end
end
