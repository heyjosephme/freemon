# frozen_string_literal: true

# Like probe.rb, but something goes wrong halfway: a trigger deletes a revenue
# the moment the migration makes the owner, the way a table rebuild could lose
# rows. Prints what the database looks like after the migration has refused.
#
#   DATABASE_URL=sqlite3:/tmp/x.sqlite3 RAILS_ENV=test \
#     bin/rails runner test/support/books_migration/tamper_probe.rb before_20261121024040.sql

require "json"

BEFORE_BOOKS = 2026_12_14_063617 # CreateSessions, the last migration before books

path = ActiveRecord::Base.connection_db_config.database
abort "#{path} already has data" if File.size?(path)

SQLite3::Database.new(path) { |db| db.execute_batch(File.read(ARGV.fetch(0))) }
ActiveRecord::Migration.verbose = false
migrations = ActiveRecord::Base.connection_pool.migration_context
migrations.migrate(BEFORE_BOOKS)

connection = ActiveRecord::Base.connection
connection.execute(<<~SQL)
  CREATE TRIGGER lose_a_revenue AFTER INSERT ON users
  BEGIN DELETE FROM revenues WHERE id = (SELECT MIN(id) FROM revenues); END
SQL
revenues = -> { connection.select_value("SELECT COUNT(*) FROM revenues") }
before = revenues.call

error = begin
  migrations.migrate
  nil
rescue StandardError => e
  e.message
end

puts JSON.generate(
  error: error,
  revenues_before: before,
  revenues_after: revenues.call,
  users: connection.select_value("SELECT COUNT(*) FROM users"),
  books_table: connection.select_value("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'books'"),
  fiscal_year_columns: connection.select_rows("PRAGMA table_info(fiscal_years)").map { |column| column[1] },
  version: migrations.current_version
)
