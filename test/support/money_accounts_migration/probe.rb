# frozen_string_literal: true

# Loads a database dump from before bank accounts were journal accounts into
# the (empty) database DATABASE_URL points at, migrates it as far as the
# migration before AddMoneyAccountsAndCollections, notes the ledger and the
# rows that must not change, runs the rest, and prints both as JSON, with
# what today's models make of the result.
#
#   DATABASE_URL=sqlite3:/tmp/x.sqlite3 RAILS_ENV=test \
#     bin/rails runner test/support/money_accounts_migration/probe.rb dump.sql
#
# MoneyAccountsMigrationTest runs it.

require "json"

BEFORE = 2026_12_15_120000
REVENUE_COLUMNS = "id, fiscal_year_id, client_name, amount, date, withholding_tax"
EXPENSE_COLUMNS = "id, fiscal_year_id, description, amount, category, business_ratio, invoice_eligible, date, purchase_channel, kind, " \
                  "accounting_method, useful_life, recurring_expense_id, recurring_month"

dump = ARGV.fetch(0)
path = ActiveRecord::Base.connection_db_config.database
abort "#{path} already has data" if File.size?(path)

SQLite3::Database.new(path) { |db| db.execute_batch(File.read(dump)) }
ActiveRecord::Migration.verbose = false
context = ActiveRecord::Base.connection_pool.migration_context
context.migrate(BEFORE)

connection = ActiveRecord::Base.connection
rows = ->(sql) { connection.select_rows(sql) }
# { "2025 102 debit" => [sum, lines] }: what the 損益計算書 and 貸借対照表 are made of.
ledger = lambda do
  rows.(<<~SQL).to_h { |year, code, side, sum, count| [ "#{year} #{code} #{side.zero? ? "debit" : "credit"}", [ sum, count ] ] }
    SELECT fiscal_years.year, accounts.code, journal_entry_lines.side, SUM(journal_entry_lines.amount), COUNT(*)
    FROM journal_entry_lines
    JOIN journal_entries ON journal_entries.id = journal_entry_lines.journal_entry_id
    JOIN fiscal_years ON fiscal_years.id = journal_entries.fiscal_year_id
    JOIN accounts ON accounts.id = journal_entry_lines.account_id
    GROUP BY 1, 2, 3 ORDER BY 1, 2, 3
  SQL
end
kept = lambda do
  { revenues: rows.("SELECT #{REVENUE_COLUMNS} FROM revenues ORDER BY id"),
    expenses: rows.("SELECT #{EXPENSE_COLUMNS} FROM expenses ORDER BY id"),
    journal_entries: rows.("SELECT id, fiscal_year_id, date, description, source_type, source_id FROM journal_entries ORDER BY id"),
    journal_entry_lines: rows.("SELECT id, journal_entry_id, side, amount FROM journal_entry_lines ORDER BY id") }
end

before = { ledger: ledger.call, kept: kept.call, accounts: rows.("SELECT code, name FROM accounts ORDER BY code") }
context.migrate
connection.schema_cache.clear!
ActiveRecord::Base.descendants.each(&:reset_column_information)

text = lambda do |view|
  Nokogiri::HTML5.fragment(ApplicationController.render(view, layout: false)).text.gsub(/[[:space:]]+/, " ").strip
end
migrated = {
  ledger: ledger.call,
  kept: kept.call.to_h { |table, list| [ table, list.first(before[:kept][table].size) ] },
  new_entries: rows.("SELECT description, source_type, COUNT(*) FROM journal_entries WHERE id > #{before[:kept][:journal_entries].last&.first.to_i} GROUP BY source_type").map { |row| row.last(2) },
  accounts: rows.("SELECT code, name, account_type FROM accounts ORDER BY code") - before[:accounts].map { |code, name| [ code, name, nil ] },
  new_accounts: rows.("SELECT code, name, account_type, system_default FROM accounts WHERE code NOT IN (#{before[:accounts].map { |code, _| connection.quote(code) }.join(", ").presence || "''"}) ORDER BY code"),
  bank_accounts: rows.("SELECT bank_accounts.bank_name, accounts.code FROM bank_accounts LEFT JOIN accounts ON accounts.id = bank_accounts.account_id ORDER BY bank_accounts.id"),
  received: rows.("SELECT COUNT(*), SUM(received_on = date), COUNT(deposit_account_id) FROM revenues").first,
  payment_accounts: rows.("SELECT COUNT(payment_account_id) FROM expenses").first.first + rows.("SELECT COUNT(payment_account_id) FROM recurring_expenses").first.first,
  received_notice: rows.("SELECT received_notice FROM books ORDER BY id").flatten,
  balance_sheets: FiscalYear.order(:year).to_h { |fiscal_year| [ fiscal_year.year, text.(Views::FiscalYears::BalanceSheet.new(fiscal_year: fiscal_year)) ] },
  income_statements: FiscalYear.order(:year).to_h { |fiscal_year| [ fiscal_year.year, text.(Views::FiscalYears::IncomeStatement.new(fiscal_year: fiscal_year)) ] },
  cashflow: FiscalYear.order(:year).to_h { |fiscal_year| [ fiscal_year.year, CashflowReport.new(fiscal_year).totals ] },
  foreign_key_violations: rows.("PRAGMA foreign_key_check").size,
  integrity: rows.("PRAGMA integrity_check").flatten
}

# Posting everything again with today's code changes nothing: the migration
# left the journal exactly as JournalEntrySync writes it.
Revenue.find_each { |revenue| JournalEntrySync.sync(revenue) }
Expense.find_each { |expense| JournalEntrySync.sync(expense) }
FiscalYear.order(:year).each { |fiscal_year| JournalEntrySync.sync(fiscal_year) }

puts JSON.pretty_generate(before: before, migrated: migrated, reposted_ledger: ledger.call)
