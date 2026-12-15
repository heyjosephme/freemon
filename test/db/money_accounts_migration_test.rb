# frozen_string_literal: true

require "test_helper"
require "open3"

# AddMoneyAccountsAndCollections on a database that already has books: three
# years of sales and expenses, an asset of each kind, 消費税 accrued and paid,
# a profile with one bank account. The probe migrates the dump in a scratch
# database and reports the ledger before and after; the figures below are
# written out, so a change in what the migration does to existing books
# fails here.
#
# What it must do: leave every row that was there as it was; record each sale
# as received on its own date, into the plain 普通預金 (so 売掛金, which only
# grew, comes back to zero); touch no expense; and end with the journal
# exactly as today's JournalEntrySync would post it.
class MoneyAccountsMigrationTest < ActiveSupport::TestCase
  PROBE = "test/support/money_accounts_migration/probe.rb"
  DUMP = "books_migration/before_20261213070000.sql"

  # 売掛金 per year, as it had been debited: what each year's clients paid
  # (sales less 源泉徴収). Nothing was ever credited.
  RECEIVABLE = { 2024 => 11_880_000, 2025 => 7_480_000, 2026 => 6_259_790 }.freeze
  # The 貸借対照表 as it read before: 普通預金 below zero, 売掛金 only growing.
  # [普通預金, 売掛金, 資産合計] at each year's end.
  BEFORE = { 2024 => [ -2_232_000, 11_880_000, 11_272_600 ], 2025 => [ -3_360_080, 19_360_000, 17_217_747 ],
             2026 => [ -3_950_460, 25_619_790, 22_496_644 ] }.freeze

  # One migration for the whole file: the probe boots Rails.
  setup { @result = (@@result ||= migrated) }

  test "each sale is collected on its own date: 売掛金 is credited what it was debited, and 普通預金 receives it" do
    before, after = @result.dig("before", "ledger"), @result.dig("migrated", "ledger")

    RECEIVABLE.each do |year, received|
      assert_equal received, before.fetch("#{year} 103 debit").first
      assert_nil before["#{year} 103 credit"], "nothing was collected before"
      assert_equal received, after.fetch("#{year} 103 credit").first
      assert_equal received, after.fetch("#{year} 102 debit").first - before.fetch("#{year} 102 debit", [ 0 ]).first
    end
    # 12 + 16 + 14 sales, one entry each, and nothing else was posted.
    assert_equal [ [ "Revenue", 42 ] ], @result.dig("migrated", "new_entries")
    assert_equal [ 42, 42, 0 ], @result.dig("migrated", "received") # all received on their own date, into no particular account
  end

  test "nothing else in the ledger moves: expenses, sales, assets, 消費税 and every credit to 普通預金 are as they were" do
    before, after = @result.dig("before", "ledger"), @result.dig("migrated", "ledger")
    collected = RECEIVABLE.keys.flat_map { |year| [ "#{year} 103 credit", "#{year} 102 debit" ] }

    assert_equal before.except(*collected), after.except(*collected)
    assert_equal [ 1_628_080, 33 ], after.fetch("2025 102 credit") # 2025's expenses and the 消費税 paid in March, still on 102
    assert_equal 0, @result.dig("migrated", "payment_accounts") # no expense or 定期経費 was given a 支払元
  end

  test "every row that was there is the same row" do
    assert_equal @result.dig("before", "kept"), @result.dig("migrated", "kept")
    assert_operator @result.dig("before", "kept", "journal_entry_lines").size, :>=, 280
    assert_equal [ 0, [ "ok" ] ], @result["migrated"].values_at("foreign_key_violations", "integrity")
  end

  test "the 貸借対照表 has the same totals, with the money in 普通預金 instead of 売掛金" do
    sheets = @result.dig("migrated", "balance_sheets")

    BEFORE.each do |year, (deposits, receivable, total)|
      sheet = sheets.fetch(year.to_s)
      assert_includes sheet, "102 普通預金#{yen(deposits + receivable)}" # 2026: −3,950,460 + 25,619,790 = 21,669,330
      assert_not_includes sheet, "売掛金"
      assert_includes sheet, "資産合計#{yen(total)}"
      assert_includes sheet, "資産 = 負債 + 資本 ✓"
    end
    assert_includes sheets.fetch("2026"), "元入金（期首）¥16,892,587当期純利益¥5,490,057" # the same as before
  end

  test "cash in is what it was: every sale in the month of its own date" do
    assert_equal({ "revenue" => 6_259_790, "expense" => 454_380, "net" => 5_805_410 }, @result.dig("migrated", "cashflow", "2026"))
    assert_equal RECEIVABLE.values, @result.dig("migrated", "cashflow").values.map { |totals| totals["revenue"] }
  end

  test "the book gets 元入金 and a journal account for its bank account, and is told once about its sales" do
    assert_equal [ [ "102-1", "普通預金（サンプル銀行）", 0, 0 ], [ "300", "元入金", 2, 1 ] ], @result.dig("migrated", "new_accounts")
    assert_equal [ [ "サンプル銀行", "102-1" ] ], @result.dig("migrated", "bank_accounts")
    assert_equal [ 1 ], @result.dig("migrated", "received_notice")
  end

  test "posting everything again with today's code changes nothing" do
    assert_equal @result.dig("migrated", "ledger"), @result["reposted_ledger"]
  end

  private

  def yen(amount) = Freemon::Yen.format(amount)

  def migrated
    Dir.mktmpdir do |dir|
      environment = { "RAILS_ENV" => "test", "DATABASE_URL" => "sqlite3:#{File.join(dir, "money.sqlite3")}" }
      output, errors, status = Open3.capture3(environment, "bin/rails", "runner", PROBE, file_fixture(DUMP).to_s, chdir: Rails.root.to_s)
      assert status.success?, "the probe failed:\n#{errors}"
      JSON.parse(output)
    end
  end
end
