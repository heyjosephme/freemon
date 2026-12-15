# frozen_string_literal: true

# The balance sheet gets what it was missing: where money was paid from and
# came into, when a sale was collected, and (through the new 元入金 account)
# opening balances.
#
#   - every bank account gets a journal account of its own under 普通預金
#     (bank_accounts.account_id, code 102-1, 102-2 …);
#   - expenses and 定期経費 say where they were paid from (payment_account_id),
#     revenues when they were received and where (received_on, deposit_account_id).
#     All three point at a journal account, not at a bank account, so deleting
#     a bank account changes no history;
#   - each book with a chart of accounts gets 元入金 (300), which the opening
#     entry balances against.
#
# What happens to data that is already there:
#
#   - expenses stay as they are: no 支払元, credited to 普通預金 (102);
#   - every revenue counts as received on its own date, into 普通預金 (102),
#     and gets the entry that says so (普通預金 / 売掛金). Before this, 売掛金
#     only ever grew. books.received_notice makes the dashboard say this once;
#   - a 消費税 payment already made stays on 普通預金 (102) too, with the
#     receipts it was paid out of. books.bank_ledgers_since is the day this
#     ran, for a book that had sales: JournalEntrySync credits a payment dated
#     before it to 102 and a later one to the default bank account's journal
#     account. A book started afterwards has no such day.
#
# No table is rebuilt (see MoveEverythingIntoBooks and
# MoveIssuerDetailsIntoBookSettings): the keys are SQLite's own
# ALTER TABLE … ADD COLUMN … REFERENCES, in place. It uses no application
# models, and before finishing it reads back what it must not have changed.
class AddMoneyAccountsAndCollections < ActiveRecord::Migration[8.1]
  DEPOSITS = "102"     # 普通預金
  RECEIVABLE = "103"   # 売掛金
  CAPITAL = "300"      # 元入金
  REVENUE_COLUMNS = "id, fiscal_year_id, client_name, amount, date, withholding_tax, created_at, updated_at"
  EXPENSE_COLUMNS = "id, fiscal_year_id, description, amount, category, business_ratio, invoice_eligible, date, created_at, updated_at, " \
                    "purchase_channel, kind, accounting_method, useful_life, recurring_expense_id, recurring_month"

  class Changed < StandardError; end

  def up
    before = untouched
    violations = foreign_key_violations

    execute "ALTER TABLE bank_accounts ADD COLUMN account_id integer REFERENCES accounts (id)"
    execute "ALTER TABLE expenses ADD COLUMN payment_account_id integer REFERENCES accounts (id)"
    execute "ALTER TABLE recurring_expenses ADD COLUMN payment_account_id integer REFERENCES accounts (id)"
    execute "ALTER TABLE revenues ADD COLUMN received_on date"
    execute "ALTER TABLE revenues ADD COLUMN deposit_account_id integer REFERENCES accounts (id)"
    execute "ALTER TABLE books ADD COLUMN received_notice boolean DEFAULT FALSE NOT NULL"
    execute "ALTER TABLE books ADD COLUMN bank_ledgers_since date"
    add_index :bank_accounts, :account_id, unique: true
    add_index :expenses, :payment_account_id
    add_index :recurring_expenses, :payment_account_id
    add_index :revenues, :deposit_account_id
    add_index :revenues, :received_on

    add_capital_accounts
    add_bank_journal_accounts
    receive_existing_revenues
    pay_consumption_tax_from_the_default_bank_account

    verify(before, violations)
  end

  def down
    raise ActiveRecord::IrreversibleMigration, "Collections have been posted to the journal. Restore the snapshot taken before the update instead."
  end

  private

  def now = @now ||= quote(connection.quoted_date(Time.current))

  def today = @today ||= quote(Date.current.iso8601)

  # 元入金, for every book that has a chart of accounts. A book that already
  # uses the code for something of its own is left alone.
  def add_capital_accounts
    taken = select_values("SELECT book_id FROM accounts WHERE code = #{quote(CAPITAL)}")
    say "#{taken.size} books already use account code #{CAPITAL}; they get no 元入金 account" if taken.any?
    execute <<~SQL.squish
      INSERT INTO accounts (book_id, code, name, name_en, account_type, system_default, created_at, updated_at)
      SELECT DISTINCT book_id, #{quote(CAPITAL)}, '元入金', 'Owner''s capital', 2, 1, #{now}, #{now} FROM accounts
      WHERE book_id NOT IN (SELECT book_id FROM accounts WHERE code = #{quote(CAPITAL)})
    SQL
  end

  # 「普通預金（サンプル銀行）」: named as BankAccount#journal_account_name names it.
  def add_bank_journal_accounts
    codes = select_rows("SELECT book_id, code FROM accounts").group_by(&:first).transform_values { |rows| rows.map(&:last) }
    select_rows("SELECT id, book_id, label, bank_name, account_type FROM bank_accounts ORDER BY id").each do |id, book_id, label, bank_name, account_type|
      taken = (codes[book_id] ||= [])
      code = (1..).lazy.map { |number| "#{DEPOSITS}-#{number}" }.find { |candidate| taken.exclude?(candidate) }
      taken << code
      called = [ label, bank_name ].map { |text| text.to_s.strip.presence }.compact.first
      name = "#{account_type == 1 ? "当座預金" : "普通預金"}#{"（#{called}）" if called}"
      account_id = insert(<<~SQL.squish)
        INSERT INTO accounts (book_id, code, name, account_type, system_default, created_at, updated_at)
        VALUES (#{quote(book_id)}, #{quote(code)}, #{quote(name)}, 0, 0, #{now}, #{now})
      SQL
      execute "UPDATE bank_accounts SET account_id = #{quote(account_id)} WHERE id = #{quote(id)}"
    end
  end

  # Until now nothing recorded a collection, so the books can only have meant
  # "paid on the day": each sale is received on its date, and what the client
  # paid (the amount less 源泉徴収) moves from 売掛金 to 普通預金.
  def receive_existing_revenues
    execute "UPDATE revenues SET received_on = date"
    execute <<~SQL.squish
      UPDATE books SET received_notice = 1, bank_ledgers_since = #{today}
      WHERE id IN (SELECT book_id FROM fiscal_years JOIN revenues ON revenues.fiscal_year_id = fiscal_years.id)
    SQL

    sales = select_rows(<<~SQL.squish)
      SELECT revenues.id, revenues.fiscal_year_id, revenues.date, revenues.client_name, revenues.amount - revenues.withholding_tax,
             deposits.id, receivable.id
      FROM revenues
      JOIN fiscal_years ON fiscal_years.id = revenues.fiscal_year_id
      JOIN accounts AS deposits ON deposits.book_id = fiscal_years.book_id AND deposits.code = #{quote(DEPOSITS)}
      JOIN accounts AS receivable ON receivable.book_id = fiscal_years.book_id AND receivable.code = #{quote(RECEIVABLE)}
      WHERE revenues.amount - revenues.withholding_tax > 0
        AND EXISTS (SELECT 1 FROM journal_entries WHERE source_type = 'Revenue' AND source_id = revenues.id)
      ORDER BY revenues.id
    SQL
    sales.each do |id, fiscal_year_id, date, client_name, received, deposits, receivable|
      entry = insert(<<~SQL.squish)
        INSERT INTO journal_entries (fiscal_year_id, date, description, source_type, source_id, created_at, updated_at)
        VALUES (#{quote(fiscal_year_id)}, #{quote(date)}, #{quote("入金: #{client_name}")}, 'Revenue', #{quote(id)}, #{now}, #{now})
      SQL
      { deposits => 0, receivable => 1 }.each do |account_id, side|
        execute <<~SQL.squish
          INSERT INTO journal_entry_lines (journal_entry_id, account_id, side, amount, created_at, updated_at)
          VALUES (#{quote(entry)}, #{quote(account_id)}, #{side}, #{quote(received)}, #{now}, #{now})
        SQL
      end
    end
    say "Posted the collection of #{sales.size} sales, each on its own date"
  end

  # The only credit to 普通預金 among a year's own entries is the 消費税 payment.
  # One dated from today on (its year was started ahead of time) hasn't been
  # made yet, and will come out of the default bank account.
  def pay_consumption_tax_from_the_default_bank_account
    execute <<~SQL.squish
      UPDATE journal_entry_lines SET account_id = bank.account_id
      FROM journal_entries AS entry
      JOIN fiscal_years ON fiscal_years.id = entry.fiscal_year_id
      JOIN accounts AS deposits ON deposits.book_id = fiscal_years.book_id AND deposits.code = #{quote(DEPOSITS)}
      JOIN bank_accounts AS bank ON bank.book_id = fiscal_years.book_id AND bank.is_default
      WHERE entry.id = journal_entry_lines.journal_entry_id AND entry.source_type = 'FiscalYear' AND entry.date >= #{today}
        AND journal_entry_lines.side = 1 AND journal_entry_lines.account_id = deposits.id AND bank.account_id IS NOT NULL
    SQL
  end

  # What must come out exactly as it went in: every revenue and expense, and
  # every journal line that was there (its account aside, for a 消費税 payment).
  def untouched
    { revenues: select_rows("SELECT #{REVENUE_COLUMNS} FROM revenues ORDER BY id"),
      expenses: select_rows("SELECT #{EXPENSE_COLUMNS} FROM expenses ORDER BY id"),
      journal_entries: select_rows("SELECT id, fiscal_year_id, date, description, source_type, source_id FROM journal_entries ORDER BY id"),
      journal_entry_lines: select_rows("SELECT id, journal_entry_id, side, amount FROM journal_entry_lines ORDER BY id") }
  end

  def foreign_key_violations = select_rows("PRAGMA foreign_key_check").size

  def verify(before, violations)
    after = untouched
    %i[revenues expenses].each do |table|
      raise Changed, "#{table} changed during the migration. Nothing has been saved." unless after[table] == before[table]
    end
    %i[journal_entries journal_entry_lines].each do |table|
      raise Changed, "#{table} lost or changed rows during the migration. Nothing has been saved." unless after[table].first(before[table].size) == before[table]
    end
    raise Changed, "The migration left rows pointing at nothing. Nothing has been saved." if foreign_key_violations > violations
    raise Changed, "A sale was left without its date of receipt. Nothing has been saved." if select_value("SELECT COUNT(*) FROM revenues WHERE received_on IS NOT date").positive?
  end
end
