# frozen_string_literal: true

# Which of its source's entries a journal entry is: a sale's `sale` or
# `collection`, an expense's `payment` or `depreciation:2027`, a year's
# `consumption_tax_accrual` or `consumption_tax_payment`, the book's `opening`.
# With it JournalEntrySync can compare what should be posted with what is, and
# leave an entry that hasn't changed alone instead of deleting and recreating
# it (docs/yuryo_denshi_choubo.md, step 1). Manual entries have none.
#
# Existing entries get theirs from what they are, not from their 摘要:
#   - the book's entry is the 開始仕訳;
#   - a year's entry in that year is the accrual, in another year the payment;
#   - a sale's entry that credits 売上高 (401) is the sale, one that credits
#     売掛金 (103) its collection;
#   - an expense's entry that credits an asset account (150, 151, 152) is that
#     year's depreciation, any other the payment.
# Where two entries of one record would get the same role, the older has it.
# An entry that fits none of this keeps no role: nothing is deleted here, and
# the next save of its record either adopts it (when it is what would be
# posted anyway) or replaces it, as every save did until now.
#
# Added in place (no table is rebuilt), with no application models, and every
# entry is read back: nothing but `role` may differ.
class AddRoleToJournalEntries < ActiveRecord::Migration[8.1]
  KEPT = "id, fiscal_year_id, date, description, source_type, source_id, created_at, updated_at"
  CREDITS = <<~SQL
    EXISTS (SELECT 1 FROM journal_entry_lines
            JOIN accounts ON accounts.id = journal_entry_lines.account_id
            WHERE journal_entry_lines.journal_entry_id = journal_entries.id AND journal_entry_lines.side = 1 AND accounts.code IN (%s))
  SQL

  def up
    before = kept
    execute "ALTER TABLE journal_entries ADD COLUMN role varchar"

    execute "UPDATE journal_entries SET role = 'opening' WHERE source_type = 'Book'"
    execute "UPDATE journal_entries SET role = 'consumption_tax_accrual' WHERE source_type = 'FiscalYear' AND fiscal_year_id = source_id"
    execute "UPDATE journal_entries SET role = 'consumption_tax_payment' WHERE source_type = 'FiscalYear' AND fiscal_year_id <> source_id"
    execute "UPDATE journal_entries SET role = 'sale' WHERE source_type = 'Revenue' AND #{CREDITS % "'401'"}"
    execute "UPDATE journal_entries SET role = 'collection' WHERE source_type = 'Revenue' AND role IS NULL AND #{CREDITS % "'103'"}"
    execute "UPDATE journal_entries SET role = 'depreciation:' || strftime('%Y', date) WHERE source_type = 'Expense' AND #{CREDITS % "'150', '151', '152'"}"
    execute "UPDATE journal_entries SET role = 'payment' WHERE source_type = 'Expense' AND role IS NULL"
    execute <<~SQL
      UPDATE journal_entries SET role = NULL
      WHERE role IS NOT NULL
        AND id NOT IN (SELECT MIN(id) FROM journal_entries WHERE role IS NOT NULL GROUP BY source_type, source_id, role)
    SQL

    execute "CREATE UNIQUE INDEX index_journal_entries_on_source_and_role ON journal_entries (source_type, source_id, role)"

    raise "journal_entries changed while their roles were set; nothing was kept" unless kept == before
    unmatched = select_value("SELECT COUNT(*) FROM journal_entries WHERE source_type IS NOT NULL AND role IS NULL")
    say "#{unmatched} generated entries fit no role; each is adopted or replaced when its record is next saved" if unmatched.positive?
  end

  def down
    execute "DROP INDEX index_journal_entries_on_source_and_role"
    execute "ALTER TABLE journal_entries DROP COLUMN role"
  end

  private

  def kept = select_rows("SELECT #{KEPT} FROM journal_entries ORDER BY id")
end
