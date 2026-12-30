# frozen_string_literal: true

# Loads a database dump from before the history into the (empty) database
# DATABASE_URL points at, migrates it as far as the migration before
# CreateLedgerVersions, notes every entry and line and what each entry says
# (read here by its own SQL, not the migration's), runs the rest, and prints
# as JSON what the migration did, what the app then makes of it, and what
# posting every record again and one real correction add to the history.
#
#   DATABASE_URL=sqlite3:/tmp/x.sqlite3 RAILS_ENV=test \
#     bin/rails runner test/support/ledger_history/migration_probe.rb dump.sql
#
# LedgerHistoryMigrationTest runs it.

require "json"

BEFORE = 2026_12_30_100000

dump = ARGV.fetch(0)
path = ActiveRecord::Base.connection_db_config.database
abort "#{path} already has data" if File.size?(path)

SQLite3::Database.new(path) { |db| db.execute_batch(File.read(dump)) }
ActiveRecord::Migration.verbose = false
context = ActiveRecord::Base.connection_pool.migration_context
context.migrate(BEFORE)

connection = ActiveRecord::Base.connection
rows = ->(sql) { connection.select_rows(sql) }
entries = -> { rows.("SELECT id, fiscal_year_id, date, description, source_type, source_id, role, created_at, updated_at FROM journal_entries ORDER BY id") }
lines = -> { rows.("SELECT id, journal_entry_id, account_id, side, amount, created_at, updated_at FROM journal_entry_lines ORDER BY id") }
accounts = -> { rows.("SELECT id, book_id, code, name, name_en, account_type, system_default, created_at, updated_at FROM accounts ORDER BY id") }
# Each entry in the 仕訳帳's order with what it says, a line at a time: [book, entry id, year, date, 摘要, [account id, code, name, side, amount]…]
said = lambda do
  rows.(<<~SQL).group_by { |row| row.first(5) }.map { |heading, of_the_entry| heading + [ of_the_entry.map { |row| row.last(5) } ] }
    SELECT fiscal_years.book_id, journal_entries.id, fiscal_years.year, journal_entries.date, journal_entries.description,
           journal_entry_lines.account_id, accounts.code, accounts.name, journal_entry_lines.side, journal_entry_lines.amount
    FROM journal_entries
    JOIN fiscal_years ON fiscal_years.id = journal_entries.fiscal_year_id
    JOIN journal_entry_lines ON journal_entry_lines.journal_entry_id = journal_entries.id
    JOIN accounts ON accounts.id = journal_entry_lines.account_id
    ORDER BY fiscal_years.book_id, journal_entries.date, journal_entries.created_at, journal_entries.id, journal_entry_lines.id
  SQL
end

before = { entries: entries.call, lines: lines.call, said: said.call, accounts: accounts.call }
context.migrate
connection.schema_cache.clear!
ActiveRecord::Base.descendants.each(&:reset_column_information)

versions = -> { rows.("SELECT book_id, record_number, version, event, content, source_type, source_id, role, user_id, trigger_type FROM ledger_versions WHERE record_type = 'journal_entry' ORDER BY id") }
numbers = rows.("SELECT id, number FROM journal_entries").to_h
recorded = versions.call
migrated = {
  entries: entries.call, lines: lines.call,
  # In the 仕訳帳's order, the numbers each book's entries were given.
  numbers: before[:said].group_by(&:first).transform_values { |of_the_book| of_the_book.map { |row| numbers.fetch(row[1]) } },
  next_numbers: rows.("SELECT id, next_entry_number FROM books ORDER BY id"),
  entered: rows.("SELECT COUNT(*) FROM journal_entries WHERE entered_at IS NOT NULL").first.first,
  versions: recorded.size, events: recorded.map { |row| row[2..3] }.tally.to_a,
  without_user_or_cause: recorded.all? { |row| row.last(2) == [ nil, nil ] },
  # Each baseline against what its entry said before the migration.
  baselines_say_what_the_entries_said: before[:said].all? do |book_id, id, year, date, description, of_the_entry|
    content = JSON.parse(recorded.find { |row| row.first(2) == [ book_id, numbers.fetch(id) ] }[4])
    content.except("lines") == { "year" => year, "date" => date.to_s, "description" => description } &&
      content["lines"].map(&:values) == of_the_entry.map { |account_id, code, name, side, amount| [ account_id, code, name, side.zero? ? "debit" : "credit", amount ] }
  end,
  sources_kept: recorded.map { |row| [ row[1], *row[5..7] ] }.sort ==
    rows.("SELECT number, source_type, source_id, role FROM journal_entries").sort,
  # AddAccountsToLedgerHistory: one baseline for each account, under its id, saying its code, name and type.
  accounts: accounts.call,
  account_versions: rows.("SELECT record_number, book_id, version, event, content FROM ledger_versions WHERE record_type = 'account' ORDER BY record_number")
    .map { |id, book_id, version, event, content| [ id, book_id, version, event, *JSON.parse(content).values_at("code", "name", "account_type") ] },
  triggers: Freemon::LedgerGuard.names(connection).sort,
  inconsistencies: Book.order(:id).flat_map { |book| LedgerHistory.inconsistencies(book) },
  foreign_key_violations: rows.("PRAGMA foreign_key_check").size,
  integrity: rows.("PRAGMA integrity_check").flatten
}

# Posting everything again: every entry is what its baseline says, so nothing is added.
Revenue.find_each { |revenue| JournalEntrySync.sync(revenue) }
Expense.find_each { |expense| JournalEntrySync.sync(expense) }
FiscalYear.order(:year).each { |fiscal_year| JournalEntrySync.sync(fiscal_year) }
reposted = { versions: versions.call.size, entries_as_migrated: entries.call == migrated[:entries], lines_as_migrated: lines.call == migrated[:lines] }

# One real correction: a second version beside the baseline, which stays, and a new entry takes the next number.
expense = Expense.order(:id).first
entry = expense.journal_entries.order(:id).first
expense.update!(amount: expense.amount + 1_000)
added = expense.fiscal_year.expenses.create!(description: "移行後の経費", amount: 1_000, date: expense.date)
corrected = {
  of_the_entry: rows.("SELECT version, event, trigger_type FROM ledger_versions WHERE record_type = 'journal_entry' AND record_number = #{entry.number} ORDER BY version"),
  baseline_still: versions.call.first(recorded.size) == recorded,
  new_entry: added.journal_entries.sole.then { |posted| [ posted.number, posted.reload.entered_at.present? ] },
  inconsistencies: Book.order(:id).flat_map { |book| LedgerHistory.inconsistencies(book) }
}

puts JSON.pretty_generate(before: before.slice(:entries, :lines, :accounts), migrated: migrated, reposted: reposted, corrected: corrected)
