# frozen_string_literal: true

# 支払先: who an expense was paid to (a shop, a company), as free text. Also on
# 定期経費, which copies it to each bill it records. Existing rows stay empty:
# nothing is guessed from the description.
#
# Added in place: `expenses` is the parent of receipt_scan_items.expense_id
# (ON DELETE SET NULL), so it is never rebuilt (see MoveEverythingIntoBooks),
# and `recurring_expenses` is left whole the same way. SQLite doesn't hold a
# string to a length; the 100 characters are the models' rule.
class AddPayeeToExpenses < ActiveRecord::Migration[8.1]
  def up
    execute "ALTER TABLE expenses ADD COLUMN payee varchar"
    execute "ALTER TABLE recurring_expenses ADD COLUMN payee varchar"
  end

  def down
    execute "ALTER TABLE recurring_expenses DROP COLUMN payee"
    execute "ALTER TABLE expenses DROP COLUMN payee"
  end
end
