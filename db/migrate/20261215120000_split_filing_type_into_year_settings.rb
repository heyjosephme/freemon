# frozen_string_literal: true

# A year's return is now described by what decides its 青色申告特別控除 (青色 or 白色,
# 記帳方式, 提出方法) instead of the amount itself, and it says how its 消費税 is settled.
#
#   blue_65 → 青色, 複式簿記, e-Tax
#   blue_10 → 青色, 簡易簿記 (e-Tax by default; it doesn't change the 10万)
#   white   → 白色
#
# 消費税 starts unset on every existing year: until the owner chooses, the app works
# it out as before (the cheapest of the methods that year allows).
#
# Every change is SQLite's own ALTER TABLE (ADD COLUMN, DROP COLUMN), never Rails'
# copy-and-rebuild, so fiscal_years isn't recreated under the tables that refer to it.
class SplitFilingTypeIntoYearSettings < ActiveRecord::Migration[8.1]
  def up
    add_column :fiscal_years, :blue_return, :boolean, null: false, default: true
    add_column :fiscal_years, :bookkeeping, :integer, null: false, default: 0 # 0 複式簿記, 1 簡易簿記
    add_column :fiscal_years, :submission, :integer, null: false, default: 0  # 0 e-Tax, 1 書面
    add_column :fiscal_years, :consumption_tax_method, :integer
    add_column :fiscal_years, :simplified_business_class, :integer

    execute <<~SQL
      UPDATE fiscal_years SET
        blue_return = (filing_type <> 2),
        bookkeeping = CASE filing_type WHEN 1 THEN 1 ELSE 0 END
    SQL
    execute "ALTER TABLE fiscal_years DROP COLUMN filing_type"
  end

  def down
    add_column :fiscal_years, :filing_type, :integer, null: false, default: 0
    execute <<~SQL
      UPDATE fiscal_years SET filing_type =
        CASE WHEN NOT blue_return THEN 2 WHEN bookkeeping = 1 OR submission = 1 THEN 1 ELSE 0 END
    SQL
    %w[simplified_business_class consumption_tax_method submission bookkeeping blue_return].each do |column|
      execute "ALTER TABLE fiscal_years DROP COLUMN #{column}"
    end
  end
end
