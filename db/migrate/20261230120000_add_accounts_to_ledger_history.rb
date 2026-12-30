# frozen_string_literal: true

# Accounts in the history of the books (LedgerHistory; step 3 of
# docs/yuryo_denshi_choubo.md): from now on a version is recorded whenever an
# account is made or its code, name or type changes, because every entry that
# uses it then reads differently and no entry's own history shows that.
#
# Every existing account gets one `baseline` version: its code, name and type
# on the day its history began, under its id. No account is touched. It uses
# no application models and reads everything back before finishing: each
# account as it was, one baseline for each saying what the account says.
#
# Like the history itself, there is no way down.
class AddAccountsToLedgerHistory < ActiveRecord::Migration[8.1]
  ACCOUNTS = "id, book_id, code, name, name_en, account_type, system_default, created_at, updated_at"
  TYPES = { 0 => "asset", 1 => "liability", 2 => "equity", 3 => "revenue", 4 => "expense" }.freeze

  def up
    before = select_rows("SELECT #{ACCOUNTS} FROM accounts ORDER BY id")
    Freemon::LedgerGuard.install(connection)

    version = Freemon::Version.current
    said.each do |id, book_id, content|
      execute <<~SQL
        INSERT INTO ledger_versions (book_id, record_type, record_number, version, event, content, app_version)
        VALUES (#{book_id}, 'account', #{id}, 1, 'baseline', #{connection.quote(JSON.generate(content))}, #{connection.quote(version)})
      SQL
    end

    raise "accounts changed while their history was being started" unless select_rows("SELECT #{ACCOUNTS} FROM accounts ORDER BY id") == before
    recorded = select_rows("SELECT record_number, book_id, content, event, version FROM ledger_versions WHERE record_type = 'account' ORDER BY record_number")
    raise "not every account has exactly one baseline" unless recorded.size == before.size && recorded.all? { |row| row.last(2) == [ "baseline", 1 ] }
    raise "a baseline doesn't say what its account says" unless recorded.map { |id, book_id, content, *| [ id, book_id, JSON.parse(content) ] } == said
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "The history is never taken back: restore the snapshot from before the update instead."
  end

  private

  # [account id, book id, what the account says] for every account.
  def said
    select_rows("SELECT id, book_id, code, name, account_type FROM accounts ORDER BY id").map do |id, book_id, code, name, type|
      [ id, book_id, { "code" => code, "name" => name, "account_type" => TYPES.fetch(type) } ]
    end
  end
end
