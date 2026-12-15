# frozen_string_literal: true

# Loads a database dump into the (empty) database DATABASE_URL points at, runs
# every pending migration, and prints as JSON what must be the same before
# and after the move into books: row counts, the links between records, the
# ledger, each year's tax results and the text of the 損益計算書 and 貸借対照表.
#
#   DATABASE_URL=sqlite3:/tmp/x.sqlite3 RAILS_ENV=test \
#     bin/rails runner test/support/books_migration/probe.rb before_20261121024040.sql
#
# BooksMigrationTest runs it and compares the output with expected_*.json,
# which this same script printed on the last commit without books (0234246).
# The "years" section (tax results, and the reports' text) is what today's rules
# compute, so it was printed again when tax rules became year-aware (TaxRules):
# 基礎控除 by year, 国保 by 年度, the 経過措置 in 本則課税, and the results' new keys.
# Counts, links and the ledger were those of 0234246 until sales began to be
# collected (AddMoneyAccountsAndCollections), which is meant to add to them
# and change nothing that was there: one more account (元入金) and one per
# bank account, and after the existing entries a 普通預金 / 売掛金 entry for
# each sale, on its own date (so 売掛金 ends at zero and 普通預金 holds what
# was received). Every row from before is the same row, and every total of the
# 貸借対照表 (資産合計, 元入金, 当期純利益) the same figure.
# MoneyAccountsMigrationTest has the figures before and after, written out.

require "json"

dump = ARGV.fetch(0)
path = ActiveRecord::Base.connection_db_config.database
abort "#{path} already has data" if File.size?(path)

SQLite3::Database.new(path) { |db| db.execute_batch(File.read(dump)) }
ActiveRecord::Migration.verbose = false
ActiveRecord::Base.connection_pool.migration_context.migrate

connection = ActiveRecord::Base.connection
rows = ->(sql) { connection.select_rows(sql) }
existing = ->(tables) { tables.select { |table| connection.table_exists?(table) } }

# Tables that existed before books. Each keeps every row.
TABLES = %w[
  fiscal_years salary_incomes revenues expenses deductions accounts journal_entries journal_entry_lines
  recurring_expenses business_profiles clients documents document_lines receipt_scans receipt_scan_items
  active_storage_blobs active_storage_attachments
].freeze

text = lambda do |view|
  html = ApplicationController.render(view, layout: false)
  Nokogiri::HTML5.fragment(html).text.gsub(/[[:space:]]+/, " ").strip
end

# Plain data only, so the output doesn't follow the models' columns.
plain = lambda do |value|
  case value
  when Hash then value.to_h { |key, item| [ key.to_s, plain.(item) ] }
  when Array then value.map { |item| plain.(item) }
  when ActiveRecord::Base then "#{value.class.name}##{value.id}"
  when Struct, Data then plain.(value.to_h)
  when Date, Time then value.iso8601
  when Numeric, String, true, false, nil then value
  else value.to_s
  end
end

figures = {
  counts: existing.(TABLES).to_h { |table| [ table, connection.select_value("SELECT COUNT(*) FROM #{table}") ] },

  # What each row points at.
  links: {
    journal_entries: rows.("SELECT id, fiscal_year_id, source_type, source_id, date FROM journal_entries ORDER BY id"),
    journal_entry_lines: rows.("SELECT id, journal_entry_id, account_id, side, amount FROM journal_entry_lines ORDER BY id"),
    expenses: rows.("SELECT id, fiscal_year_id, recurring_expense_id, recurring_month FROM expenses ORDER BY id"),
    revenues: rows.("SELECT id, fiscal_year_id FROM revenues ORDER BY id"),
    attachments: rows.("SELECT id, name, record_type, record_id, blob_id FROM active_storage_attachments ORDER BY id"),
    documents: (rows.("SELECT id, kind, number, status, client_id, revenue_id, source_document_id FROM documents ORDER BY id") if connection.table_exists?("documents")),
    receipt_scan_items: (rows.("SELECT id, receipt_scan_id, expense_id FROM receipt_scan_items ORDER BY id") if connection.table_exists?("receipt_scan_items"))
  }.compact,

  # Debits and credits per year and account: what the P&L and B/S are made of.
  ledger: rows.(<<~SQL),
    SELECT fiscal_years.year, accounts.code, journal_entry_lines.side, SUM(journal_entry_lines.amount), COUNT(*)
    FROM journal_entry_lines
    JOIN journal_entries ON journal_entries.id = journal_entry_lines.journal_entry_id
    JOIN fiscal_years ON fiscal_years.id = journal_entries.fiscal_year_id
    JOIN accounts ON accounts.id = journal_entry_lines.account_id
    GROUP BY 1, 2, 3 ORDER BY 1, 2, 3
  SQL

  years: FiscalYear.order(:year).map do |fiscal_year|
    {
      year: fiscal_year.year,
      total_revenue: fiscal_year.total_revenue,
      total_expenses: fiscal_year.total_expenses,
      business_profit: fiscal_year.business_profit,
      consumption_tax_expense: fiscal_year.consumption_tax_expense,
      income_tax: IncomeTaxCalculator.new(fiscal_year).calculate,
      consumption_tax: ConsumptionTaxCalculator.new(fiscal_year).calculate,
      reserve: TaxReserveEstimator.new(fiscal_year).calculate,
      fixed_asset_tax: FixedAssetTaxEstimator.new(fiscal_year).calculate,
      cashflow: CashflowReport.new(fiscal_year).months,
      depreciation: fiscal_year.depreciation_table_assets.map { |asset| [ asset.id, asset.deduction_for(fiscal_year.year) ] },
      income_statement: text.(Views::FiscalYears::IncomeStatement.new(fiscal_year: fiscal_year)),
      balance_sheet: text.(Views::FiscalYears::BalanceSheet.new(fiscal_year: fiscal_year))
    }
  end
}

# After the move: who owns what. Absent before books existed.
if connection.table_exists?("books")
  owned = %w[fiscal_years accounts recurring_expenses clients documents business_profiles receipt_scans]
  figures[:books] = {
    users: rows.("SELECT id, email_address FROM users ORDER BY id"),
    books: rows.("SELECT id, user_id, name, entity_type FROM books ORDER BY id"),
    book_ids: owned.to_h { |table| [ table, rows.("SELECT DISTINCT book_id FROM #{table}").flatten ] },
    # Whoever was here before addresses were verified counts as verified.
    unverified_users: rows.("SELECT COUNT(*) FROM users WHERE verified_at IS NULL").flatten.sole,
    foreign_key_violations: rows.("PRAGMA foreign_key_check").size
  }
end

puts JSON.pretty_generate(plain.(figures))
