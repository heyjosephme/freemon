# frozen_string_literal: true

# 源泉徴収税額 the client withheld from a sale. Existing revenues have none.
class AddWithholdingTaxToRevenues < ActiveRecord::Migration[8.1]
  def change
    add_column :revenues, :withholding_tax, :integer, default: 0, null: false
  end
end
