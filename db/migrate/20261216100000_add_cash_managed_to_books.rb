# frozen_string_literal: true

# 現金を管理する: whether the book's business takes or keeps cash (a register,
# a safe). Off, which is where every book starts, 現金 is not offered as 支払元
# or as where a sale was received; records that already name it keep it.
#
# Added in place: `books` is the parent of sessions.book_id (ON DELETE SET
# NULL), so it is never rebuilt (see MoveEverythingIntoBooks).
class AddCashManagedToBooks < ActiveRecord::Migration[8.1]
  def up
    execute "ALTER TABLE books ADD COLUMN cash_managed boolean DEFAULT FALSE NOT NULL"
  end

  def down
    execute "ALTER TABLE books DROP COLUMN cash_managed"
  end
end
