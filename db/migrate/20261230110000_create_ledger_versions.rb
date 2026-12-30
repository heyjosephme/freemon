# frozen_string_literal: true

# The history of the books (LedgerHistory; docs/yuryo_denshi_choubo.md, step
# 2): `ledger_versions`, to which a row is added for every creation,
# correction and deletion of a journal entry and from which nothing is ever
# changed or removed (the triggers of Freemon::LedgerGuard, installed here
# and by the app from then on, since db/schema.rb can't hold them).
#
# Each entry gets its 伝票番号 (`journal_entries.number`, counted per book by
# `books.next_entry_number`) and, from now on, its 入力日 (`entered_at`).
#
# Existing entries are numbered per book in the order the 仕訳帳 lists them
# (date, then when and in which order they were written) and each gets one
# `baseline` version: what it was on the day the history began. Their 入力日
# stays empty, because nothing recorded it (`created_at` was reset at every
# save of the record behind the entry). No entry and no line is otherwise
# touched.
#
# The columns are added in place (no table is rebuilt), it uses no
# application models, and it reads everything back before finishing: every
# entry and line as it was, the numbers 1 to n in each book, one baseline for
# each entry saying what the entry says.
#
# There is no way down. A history can't be half taken back: a mistake here is
# undone by restoring the snapshot taken before the update, or put right by a
# later migration.
class CreateLedgerVersions < ActiveRecord::Migration[8.1]
  ENTRIES = "id, fiscal_year_id, date, description, source_type, source_id, role, created_at, updated_at"
  LINES = "id, journal_entry_id, account_id, side, amount, created_at, updated_at"
  SIDES = { 0 => "debit", 1 => "credit" }.freeze

  def up
    before = kept

    execute "ALTER TABLE books ADD COLUMN next_entry_number integer NOT NULL DEFAULT 1"
    execute "ALTER TABLE journal_entries ADD COLUMN number integer"
    execute "ALTER TABLE journal_entries ADD COLUMN entered_at datetime(6)"
    execute "CREATE INDEX index_journal_entries_on_number ON journal_entries (number)"

    create_table :ledger_versions do |t|
      t.references :book, null: false, foreign_key: true, index: false
      t.string :record_type, null: false
      t.integer :record_number, null: false
      t.integer :version, null: false
      t.string :event, null: false
      t.datetime :recorded_at, null: false, default: -> { "CURRENT_TIMESTAMP" }
      t.json :content, null: false
      t.string :source_type
      t.integer :source_id
      t.string :role
      t.string :trigger_type
      t.integer :trigger_id
      t.string :trigger_event
      t.integer :user_id
      t.string :app_version
      t.check_constraint "event IN ('baseline', 'created', 'corrected', 'deleted')", name: "ledger_versions_event"
      t.index [ :book_id, :record_type, :record_number, :version ], unique: true, name: "index_ledger_versions_on_record_and_version"
    end
    Freemon::LedgerGuard.install(connection)

    baseline
    verify(before)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "The history is never taken back: restore the snapshot from before the update instead."
  end

  private

  def kept
    { entries: select_rows("SELECT #{ENTRIES} FROM journal_entries ORDER BY id"), lines: select_rows("SELECT #{LINES} FROM journal_entry_lines ORDER BY id") }
  end

  # [entry id, book id, source type, source id, role, content] in each book's 仕訳帳 order.
  def entries
    lines = select_rows(<<~SQL).group_by(&:first)
      SELECT journal_entry_lines.journal_entry_id, journal_entry_lines.account_id, accounts.code, accounts.name, journal_entry_lines.side, journal_entry_lines.amount
      FROM journal_entry_lines JOIN accounts ON accounts.id = journal_entry_lines.account_id
      ORDER BY journal_entry_lines.journal_entry_id, journal_entry_lines.id
    SQL
    select_rows(<<~SQL).map do |id, book_id, year, date, description, source_type, source_id, role|
      SELECT journal_entries.id, fiscal_years.book_id, fiscal_years.year, journal_entries.date, journal_entries.description,
             journal_entries.source_type, journal_entries.source_id, journal_entries.role
      FROM journal_entries JOIN fiscal_years ON fiscal_years.id = journal_entries.fiscal_year_id
      ORDER BY fiscal_years.book_id, journal_entries.date, journal_entries.created_at, journal_entries.id
    SQL
      content = { "year" => year, "date" => date.to_s, "description" => description,
                  "lines" => lines.fetch(id, []).map do |_, account_id, code, name, side, amount|
                    { "account_id" => account_id, "account_code" => code, "account_name" => name, "side" => SIDES.fetch(side), "amount" => amount }
                  end }
      [ id, book_id, source_type, source_id, role, content ]
    end
  end

  def baseline
    version = Freemon::Version.current
    entries.group_by { |entry| entry[1] }.each do |book_id, of_the_book|
      of_the_book.each.with_index(1) do |(id, _, source_type, source_id, role, content), number|
        execute "UPDATE journal_entries SET number = #{number} WHERE id = #{id}"
        execute <<~SQL
          INSERT INTO ledger_versions (book_id, record_type, record_number, version, event, content, source_type, source_id, role, app_version)
          VALUES (#{book_id}, 'journal_entry', #{number}, 1, 'baseline', #{connection.quote(JSON.generate(content))},
                  #{connection.quote(source_type)}, #{connection.quote(source_id)}, #{connection.quote(role)}, #{connection.quote(version)})
        SQL
      end
      execute "UPDATE books SET next_entry_number = #{of_the_book.size + 1} WHERE id = #{book_id}"
    end
  end

  def verify(before)
    raise "journal entries or their lines changed while the history was being started" unless kept == before

    now = entries
    recorded = select_rows("SELECT book_id, record_number, content, event, version FROM ledger_versions ORDER BY book_id, record_number")
    sources = "source_type, source_id, role"
    of_versions = select_rows("SELECT book_id, record_number, #{sources} FROM ledger_versions ORDER BY 1, 2")
    of_entries = select_rows("SELECT fiscal_years.book_id, number, #{sources} FROM journal_entries JOIN fiscal_years ON fiscal_years.id = journal_entries.fiscal_year_id ORDER BY 1, 2")
    raise "a baseline doesn't name the record its entry belongs to" unless of_versions == of_entries
    numbers = select_rows("SELECT fiscal_years.book_id, journal_entries.number FROM journal_entries JOIN fiscal_years ON fiscal_years.id = journal_entries.fiscal_year_id ORDER BY 1, 2")
    counters = select_rows("SELECT id, next_entry_number FROM books").to_h

    raise "not every entry has exactly one baseline" unless recorded.size == now.size && recorded.all? { |row| row.last(2) == [ "baseline", 1 ] }
    numbers.group_by(&:first).each do |book_id, rows|
      raise "book #{book_id}: the numbers are not 1 to #{rows.size}" unless rows.map(&:last) == (1..rows.size).to_a
      raise "book #{book_id}: the next number is not #{rows.size + 1}" unless counters[book_id] == rows.size + 1
    end
    contents = now.group_by { |entry| entry[1] }.flat_map { |book_id, rows| rows.each.with_index(1).map { |row, number| [ book_id, number, row.last ] } }
    raise "a baseline doesn't say what its entry says" unless recorded.map { |book_id, number, content, *| [ book_id, number, JSON.parse(content) ] } == contents.sort_by { |row| row.first(2) }
  end
end
