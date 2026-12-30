# frozen_string_literal: true

module Freemon
  # The triggers that keep `ledger_versions` (LedgerHistory) append-only: a
  # recorded version is never changed, deleted or replaced, and versions of a
  # record are added in order.
  #
  # They live here and not in db/schema.rb, which can't hold a trigger: a
  # database made by db:schema:load would have the table and no guard. So they
  # are installed by code, idempotently, from three places: the migration that
  # creates the table, the app's boot, and LedgerHistory before every row it
  # writes. The last is the rule: no database, however it was made, holds a
  # version without them.
  #
  # The demo never installs them, because its nightly reset deletes every
  # table. A database that has ever run outside the demo keeps them, and
  # nothing in the code drops or disables them (LedgerGuardTest reads the
  # source for that): a reset pointed at real books fails on them and rolls
  # back.
  module LedgerGuard
    TABLE = "ledger_versions"
    SAME_RECORD = "book_id = NEW.book_id AND record_type = NEW.record_type AND record_number = NEW.record_number"

    TRIGGERS = {
      "ledger_versions_append_only_update" => <<~SQL,
        CREATE TRIGGER IF NOT EXISTS ledger_versions_append_only_update BEFORE UPDATE ON ledger_versions
        BEGIN SELECT RAISE(ABORT, 'ledger_versions is append-only: a recorded version is never changed'); END
      SQL
      "ledger_versions_append_only_delete" => <<~SQL,
        CREATE TRIGGER IF NOT EXISTS ledger_versions_append_only_delete BEFORE DELETE ON ledger_versions
        BEGIN SELECT RAISE(ABORT, 'ledger_versions is append-only: a recorded version is never deleted'); END
      SQL
      # INSERT OR REPLACE deletes the row it replaces without firing the delete
      # trigger (recursive_triggers is off), so both of its forms are stopped
      # before the insert: one that names an existing id here, one that repeats
      # a record's version by the trigger below.
      "ledger_versions_new_rows_only" => <<~SQL,
        CREATE TRIGGER IF NOT EXISTS ledger_versions_new_rows_only BEFORE INSERT ON ledger_versions
        WHEN EXISTS (SELECT 1 FROM ledger_versions WHERE id = NEW.id)
        BEGIN SELECT RAISE(ABORT, 'ledger_versions is append-only: a recorded version is never replaced'); END
      SQL
      "ledger_versions_in_sequence" => <<~SQL
        CREATE TRIGGER IF NOT EXISTS ledger_versions_in_sequence BEFORE INSERT ON ledger_versions
        WHEN NEW.version <> 1 + COALESCE((SELECT MAX(version) FROM ledger_versions WHERE #{SAME_RECORD}), 0)
        BEGIN SELECT RAISE(ABORT, 'ledger_versions: the versions of a record are added in order, one at a time'); END
      SQL
    }.freeze

    class << self
      def install(connection)
        return if Freemon::Demo.enabled? || installed?(connection)

        TRIGGERS.each_value { |sql| connection.execute(sql) }
      end

      def installed?(connection) = (TRIGGERS.keys - names(connection)).empty?

      # Asked of the database every time, never remembered: a trigger made
      # inside a transaction goes with it when it is rolled back.
      def names(connection)
        connection.execute("SELECT name FROM sqlite_master WHERE type = 'trigger' AND tbl_name = '#{TABLE}'").map { |row| row["name"] }
      end
    end
  end
end
