# frozen_string_literal: true

# Loads a database dump from before journal entries had roles into the (empty)
# database DATABASE_URL points at, migrates it as far as the migration before
# AddRoleToJournalEntries, adds two entries no role fits, notes every entry
# and line, runs the rest, and prints as JSON what the migration did and what
# posting every record again with today's JournalEntrySync then changes.
#
#   DATABASE_URL=sqlite3:/tmp/x.sqlite3 RAILS_ENV=test \
#     bin/rails runner test/support/journal_roles_migration/probe.rb dump.sql
#
# JournalRolesMigrationTest runs it.

require "json"

BEFORE = 2026_12_30_090000

dump = ARGV.fetch(0)
path = ActiveRecord::Base.connection_db_config.database
abort "#{path} already has data" if File.size?(path)

SQLite3::Database.new(path) { |db| db.execute_batch(File.read(dump)) }
ActiveRecord::Migration.verbose = false
context = ActiveRecord::Base.connection_pool.migration_context
context.migrate(BEFORE)

connection = ActiveRecord::Base.connection
rows = ->(sql) { connection.select_rows(sql) }
entries = -> { rows.("SELECT id, fiscal_year_id, date, description, source_type, source_id, created_at, updated_at FROM journal_entries ORDER BY id") }
lines = -> { rows.("SELECT id, journal_entry_id, account_id, side, amount, created_at, updated_at FROM journal_entry_lines ORDER BY id") }

# Two entries the rules can't place: a second copy of an expense's entry, and
# an entry of a sale that credits neither 売上高 nor 売掛金.
copied = rows.("SELECT id FROM journal_entries WHERE source_type = 'Expense' ORDER BY id LIMIT 1").first.first
connection.execute(<<~SQL)
  INSERT INTO journal_entries (fiscal_year_id, date, description, source_type, source_id, created_at, updated_at)
  SELECT fiscal_year_id, date, description, source_type, source_id, created_at, updated_at FROM journal_entries WHERE id = #{copied}
SQL
duplicate = rows.("SELECT MAX(id) FROM journal_entries").first.first
connection.execute(<<~SQL)
  INSERT INTO journal_entry_lines (journal_entry_id, account_id, side, amount, created_at, updated_at)
  SELECT #{duplicate}, account_id, side, amount, created_at, updated_at FROM journal_entry_lines WHERE journal_entry_id = #{copied} ORDER BY id
SQL
connection.execute(<<~SQL)
  INSERT INTO journal_entries (fiscal_year_id, date, description, source_type, source_id, created_at, updated_at)
  SELECT fiscal_year_id, date, 'むかしの仕訳', 'Revenue', id, created_at, updated_at FROM revenues ORDER BY id LIMIT 1
SQL
stray = rows.("SELECT MAX(id) FROM journal_entries").first.first
bank, cash = %w[102 101].map { |code| rows.("SELECT id FROM accounts WHERE code = '#{code}' ORDER BY id LIMIT 1").first.first }
connection.execute(<<~SQL)
  INSERT INTO journal_entry_lines (journal_entry_id, account_id, side, amount, created_at, updated_at)
  VALUES (#{stray}, #{cash}, 0, 100, '2026-01-01', '2026-01-01'), (#{stray}, #{bank}, 1, 100, '2026-01-01', '2026-01-01')
SQL

before = { entries: entries.call, lines: lines.call }
context.migrate
connection.schema_cache.clear!
ActiveRecord::Base.descendants.each(&:reset_column_information)

roles = -> { rows.("SELECT id, role FROM journal_entries ORDER BY id").to_h }
migrated = {
  entries: entries.call, lines: lines.call, roles: roles.call,
  counts: rows.("SELECT source_type, CASE WHEN role LIKE 'depreciation:%' THEN 'depreciation' ELSE role END, COUNT(*) FROM journal_entries GROUP BY 1, 2 ORDER BY 1, 2"),
  depreciation_years_match: rows.("SELECT COUNT(*) FROM journal_entries WHERE role LIKE 'depreciation:%' AND role <> 'depreciation:' || strftime('%Y', date)").first.first.zero?,
  foreign_key_violations: rows.("PRAGMA foreign_key_check").size,
  integrity: rows.("PRAGMA integrity_check").flatten
}

# Posting everything again with today's code: every entry that has its role is already what would be posted.
Revenue.find_each { |revenue| JournalEntrySync.sync(revenue) }
Expense.find_each { |expense| JournalEntrySync.sync(expense) }
FiscalYear.order(:year).each { |fiscal_year| JournalEntrySync.sync(fiscal_year) }
Book.find_each { |book| OpeningBalances.new(book).then { |balances| balances.save(balances.amounts.transform_keys(&:to_s).transform_values(&:to_s)) } }

reposted = { entries: entries.call, lines: lines.call, roles: roles.call }
changed = ->(was, now) { (was - now).map(&:first) }
puts JSON.pretty_generate(
  duplicate: duplicate, stray: stray, before: before, migrated: migrated,
  reposted: { gone_or_changed_entries: changed.(migrated[:entries], reposted[:entries]), new_or_changed_entries: changed.(reposted[:entries], migrated[:entries]),
              gone_or_changed_lines: changed.(migrated[:lines], reposted[:lines]).size, new_or_changed_lines: changed.(reposted[:lines], migrated[:lines]).size,
              roles_changed: (reposted[:roles].to_a - migrated[:roles].to_a).map(&:first) }
)
