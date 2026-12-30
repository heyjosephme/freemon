# frozen_string_literal: true

# Run in a database that was just made from db/schema.rb (bin/rails
# db:prepare, as a new install and the Docker image make theirs), which
# carries no trigger: says which triggers the app's boot put there before
# anything was written, what the database then answers to each way of
# changing a recorded version, and what the demo's reset does when it is
# pointed at this database.
#
#   bin/rails runner test/support/ledger_history/fresh_database_probe.rb
#
# LedgerGuardTest runs it, in production with a scratch STORAGE_DIR.

require "json"

connection = ActiveRecord::Base.connection
at_boot = { triggers: Freemon::LedgerGuard.names(connection).sort, versions: LedgerVersion.count }

user = User.create!(email_address: "probe@example.com", password: SecureRandom.base58(32), verified_at: Time.current)
book = user.books.create!(name: "帳簿")
fiscal_year = book.fiscal_years.create!(year: 2028)
fiscal_year.expenses.create!(description: "設備", amount: 10_000, date: Date.new(2028, 1, 31))
version = book.ledger_versions.of_entries.sole
recorded = -> { connection.select_rows("SELECT id, book_id, record_number, version, event, content FROM ledger_versions ORDER BY id") }
before = recorded.call

row = "#{book.id}, 'journal_entry', %s, %s, 'created', '{}'"
columns = "book_id, record_type, record_number, version, event, content"
attempts = {
  update: "UPDATE ledger_versions SET event = 'deleted' WHERE id = #{version.id}",
  delete: "DELETE FROM ledger_versions WHERE id = #{version.id}",
  replace_by_id: "INSERT OR REPLACE INTO ledger_versions (id, #{columns}) VALUES (#{version.id}, #{row % [ 999, 1 ]})",
  replace_by_record: "INSERT OR REPLACE INTO ledger_versions (#{columns}) VALUES (#{row % [ version.record_number, 1 ]})",
  upsert_by_record: "INSERT INTO ledger_versions (#{columns}) VALUES (#{row % [ version.record_number, 1 ]}) " \
                    "ON CONFLICT (book_id, record_type, record_number, version) DO UPDATE SET event = 'deleted'",
  upsert_by_id: "INSERT INTO ledger_versions (id, #{columns}) VALUES (#{version.id}, #{row % [ 999, 1 ]}) ON CONFLICT (id) DO UPDATE SET event = 'deleted'",
  out_of_sequence: "INSERT INTO ledger_versions (#{columns}) VALUES (#{row % [ version.record_number, 3 ]})"
}
answers = attempts.transform_values do |sql|
  connection.execute(sql)
  "allowed"
rescue ActiveRecord::StatementInvalid => error
  error.message[/ledger_versions.*/]
end
unchanged = recorded.call == before

# The demo's reset, on a database that isn't the demo's.
Rails.configuration.x.demo = true
reset = begin
  Freemon::Demo.reset!
  "allowed"
rescue ActiveRecord::StatementInvalid => error
  error.message[/ledger_versions.*/]
end
Rails.configuration.x.demo = false

puts JSON.generate(at_boot: at_boot, answers: answers, unchanged: unchanged, reset: reset,
                   after_reset: [ User.count, Book.count, Expense.count, JournalEntry.count, LedgerVersion.of_entries.count, LedgerVersion.of_accounts.count ],
                   triggers: Freemon::LedgerGuard.names(connection).sort, inconsistencies: LedgerHistory.inconsistencies(book))
