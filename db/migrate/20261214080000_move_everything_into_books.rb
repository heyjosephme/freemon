# frozen_string_literal: true

# Books: every record now belongs to a book, and every book to a user. Until
# now the whole database was implicitly one book, so whatever is in it moves
# into a single book owned by a single user. A database with nothing in it
# gets the tables and no user.
#
# Nothing is dropped or deleted: the seven tables everything else hangs from
# gain a book_id, and their unique indexes become per book. SQLite rebuilds a
# table to add a foreign key or a NOT NULL, so before finishing the migration
# reads back every row of every table that existed and compares it with what
# was there when it started. Any difference, or any foreign key that wasn't
# already broken, raises, which rolls the whole migration back (it runs in one
# transaction) and leaves the database exactly as it was.
#
# It uses no application models, so it keeps working as they change.
class MoveEverythingIntoBooks < ActiveRecord::Migration[8.1]
  OWNED = %i[fiscal_years accounts recurring_expenses clients documents business_profiles receipt_scans].freeze
  NEW_TABLES = %w[books].freeze
  BOOKKEEPING = %w[schema_migrations ar_internal_metadata users sessions].freeze

  # The owner of a database that had no users: the person bin/freemon signs
  # in. The password is random and never shown; nobody signs in with it.
  OWNER_EMAIL = "owner@freemon.localhost"
  DEFAULT_BOOK_NAME = "帳簿"

  class Unchanged < StandardError; end

  def up
    before = snapshot
    already_broken = broken_foreign_keys
    healthy = integrity

    create_table :books do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      # 0 個人事業主 (sole proprietor), 1 法人 (corporation, not implemented yet).
      t.integer :entity_type, default: 0, null: false
      t.timestamps
    end
    # The book a signed-in browser is looking at.
    add_reference :sessions, :book, foreign_key: { on_delete: :nullify }

    OWNED.each { |table| add_reference table, :book, foreign_key: true, index: false }
    move_into_one_book
    OWNED.each { |table| change_column_null table, :book_id, false }

    remove_index :fiscal_years, :year, unique: true
    add_index :fiscal_years, [ :book_id, :year ], unique: true
    remove_index :accounts, :code, unique: true
    add_index :accounts, [ :book_id, :code ], unique: true
    remove_index :documents, [ :kind, :number ], unique: true
    add_index :documents, [ :book_id, :kind, :number ], unique: true
    add_index :business_profiles, :book_id, unique: true
    add_index :clients, :book_id
    add_index :recurring_expenses, :book_id
    remove_index :receipt_scans, :sha256
    add_index :receipt_scans, [ :book_id, :sha256 ]

    verify_unchanged(before, already_broken, healthy)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Books can't be folded back into one database. Restore the snapshot taken before the update instead."
  end

  private

  def move_into_one_book
    return if OWNED.none? { |table| select_value("SELECT 1 FROM #{quote_table_name(table)} LIMIT 1") }

    now = connection.quoted_date(Time.current)
    user_id = select_value("SELECT id FROM users ORDER BY id LIMIT 1") || insert(<<~SQL.squish)
      INSERT INTO users (email_address, password_digest, created_at, updated_at)
      VALUES (#{quote(OWNER_EMAIL)}, #{quote(BCrypt::Password.create(SecureRandom.base58(32)))}, #{quote(now)}, #{quote(now)})
    SQL
    name = select_value("SELECT COALESCE(NULLIF(trade_name, ''), NULLIF(name, '')) FROM business_profiles ORDER BY id LIMIT 1") || DEFAULT_BOOK_NAME
    book_id = insert(<<~SQL.squish)
      INSERT INTO books (user_id, name, entity_type, created_at, updated_at)
      VALUES (#{quote(user_id)}, #{quote(name)}, 0, #{quote(now)}, #{quote(now)})
    SQL
    OWNED.each { |table| execute("UPDATE #{quote_table_name(table)} SET book_id = #{quote(book_id)}") }

    say "Moved #{OWNED.map { |table| "#{select_value("SELECT COUNT(*) FROM #{quote_table_name(table)}")} #{table}" }.join(", ")} " \
        "into the book #{name.inspect} of user ##{user_id}"
  end

  # Every row of every table that holds data, by its original columns.
  def snapshot
    (tables - NEW_TABLES - BOOKKEEPING).sort.to_h do |table|
      names = columns(table).map(&:name)
      [ table, { columns: names, rows: rows_of(table, names) } ]
    end
  end

  def rows_of(table, names)
    select_rows("SELECT #{names.map { |name| quote_column_name(name) }.join(", ")} FROM #{quote_table_name(table)} ORDER BY #{quote_column_name(names.first)}")
  end

  # [table, rowid, parent table] of each row pointing at a parent that isn't there.
  def broken_foreign_keys = select_rows("PRAGMA foreign_key_check").map { |row| row.first(3) }

  def integrity = select_values("PRAGMA integrity_check")

  def verify_unchanged(before, already_broken, healthy)
    before.each do |table, was|
      now = rows_of(table, was[:columns])
      next if now == was[:rows]

      raise Unchanged, "#{table} changed during the migration (#{was[:rows].size} rows before, #{now.size} after, " \
                       "#{(was[:rows] - now).size} of the original rows missing or altered). Nothing has been saved."
    end

    OWNED.each do |table|
      orphans = select_value("SELECT COUNT(*) FROM #{quote_table_name(table)} WHERE book_id IS NULL")
      raise Unchanged, "#{orphans} rows of #{table} were left without a book. Nothing has been saved." unless orphans.zero?
    end

    # Only what this migration did: a database that came with a dangling row
    # (or a complaint from SQLite) keeps it, and is told so, rather than being
    # stuck on the old version.
    broken = broken_foreign_keys - already_broken
    raise Unchanged, "The migration broke #{broken.size} foreign keys (#{broken.first(5).inspect}). Nothing has been saved." if broken.any?
    raise Unchanged, "SQLite's integrity check changed: #{integrity.first(5).inspect}. Nothing has been saved." unless integrity == healthy

    say "Note: #{already_broken.size} rows already pointed at a record that doesn't exist (#{already_broken.first(5).inspect}); left as they were" if already_broken.any?
    say "Note: SQLite's integrity check already reported #{healthy.first(3).inspect} before this migration" unless healthy == [ "ok" ]
    say "Checked #{before.sum { |_, was| was[:rows].size }} rows in #{before.size} tables: all as they were"
  end
end
