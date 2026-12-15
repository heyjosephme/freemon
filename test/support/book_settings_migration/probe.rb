# frozen_string_literal: true

# Loads a database dump from before 事業者情報 became the book's settings into
# the (empty) database DATABASE_URL points at, migrates it as far as the
# migration before MoveIssuerDetailsIntoBookSettings, notes what the profile
# and the documents hold, runs the rest, and prints both as JSON.
#
#   DATABASE_URL=sqlite3:/tmp/x.sqlite3 RAILS_ENV=test \
#     bin/rails runner test/support/book_settings_migration/probe.rb dump.sql
#
# BookSettingsMigrationTest runs it.

require "json"

BEFORE = 2026_12_15_100000
OLD_DOCUMENT_COLUMNS = %w[id book_id kind status number issued_on transacted_on due_on client_id recipient_name recipient_honorific
                          recipient_postal_code recipient_address subject proviso notes tax_inclusive withholding source_document_id
                          revenue_id created_at updated_at].freeze
KEPT_PROFILE_COLUMNS = %w[id book_id trade_name name phone email registration_number created_at updated_at].freeze

dump = ARGV.fetch(0)
path = ActiveRecord::Base.connection_db_config.database
abort "#{path} already has data" if File.size?(path)

SQLite3::Database.new(path) { |db| db.execute_batch(File.read(dump)) }
ActiveRecord::Migration.verbose = false
context = ActiveRecord::Base.connection_pool.migration_context
context.migrate(BEFORE)

connection = ActiveRecord::Base.connection
rows = ->(sql) { connection.select_all(sql).to_a }
kept = lambda do
  { documents: rows.("SELECT #{OLD_DOCUMENT_COLUMNS.join(", ")} FROM documents ORDER BY id"),
    document_lines: rows.("SELECT * FROM document_lines ORDER BY id"),
    business_profiles: rows.("SELECT #{KEPT_PROFILE_COLUMNS.join(", ")} FROM business_profiles ORDER BY id"),
    attachments: rows.("SELECT * FROM active_storage_attachments ORDER BY id") }
end

before = kept.call
context.migrate
connection.schema_cache.clear!
ActiveRecord::Base.descendants.each(&:reset_column_information)

puts JSON.pretty_generate(
  kept_before: before,
  kept_after: kept.call,
  profile_columns: connection.columns("business_profiles").map(&:name),
  registered_on: rows.("SELECT registered_on FROM business_profiles").map(&:values).flatten,
  addresses: rows.("SELECT book_id, label, postal_code, address, is_default FROM business_addresses ORDER BY id"),
  bank_accounts: rows.("SELECT book_id, label, bank_name, branch, account_type, number, holder, is_default FROM bank_accounts ORDER BY id"),
  links: rows.("SELECT id, business_address_id, bank_account_id FROM documents ORDER BY id").map(&:values),
  # What each document prints, through today's models.
  issuers: Document.order(:id).to_h { |document| [ document.number, document.issuer.to_h.merge(bank: document.issuer.bank&.to_h).transform_keys(&:to_s) ] },
  recorded: rows.("SELECT number FROM documents WHERE issuer_trade_name IS NOT NULL OR issuer_name IS NOT NULL ORDER BY id").map(&:values).flatten,
  foreign_key_violations: rows.("PRAGMA foreign_key_check").size,
  integrity: rows.("PRAGMA integrity_check").map(&:values).flatten
)
