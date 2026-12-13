# frozen_string_literal: true

# 単位 on line items (時間, 日, 式…) and 支払条件 on clients, which fills a new
# 請求書's 支払期限 from its issue date.
class AddUnitToDocumentLinesAndPaymentTermsToClients < ActiveRecord::Migration[8.1]
  def change
    add_column :document_lines, :unit, :string
    add_column :clients, :payment_terms, :integer
  end
end
