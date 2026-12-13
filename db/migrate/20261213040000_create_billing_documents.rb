# frozen_string_literal: true

# 請求書・領収書: the issuer's details, the clients they go to, and the documents
# with their line items.
class CreateBillingDocuments < ActiveRecord::Migration[8.1]
  def change
    create_table :business_profiles do |t|
      t.string :trade_name
      t.string :name
      t.string :postal_code
      t.string :address
      t.string :phone
      t.string :email
      t.string :registration_number
      t.string :bank_name
      t.string :bank_branch
      t.integer :bank_account_type, default: 0, null: false
      t.string :bank_account_number
      t.string :bank_account_holder
      t.timestamps
    end

    create_table :clients do |t|
      t.string :name, null: false
      t.integer :honorific, default: 0, null: false
      t.string :postal_code
      t.string :address
      t.text :notes
      t.timestamps
    end

    create_table :documents do |t|
      t.integer :kind, default: 0, null: false
      t.integer :status, default: 0, null: false
      t.string :number, null: false
      t.date :issued_on, null: false
      t.date :transacted_on
      t.date :due_on
      t.references :client, null: false, foreign_key: true
      # The recipient as printed, copied from the client when the document is issued.
      t.string :recipient_name
      t.string :recipient_honorific
      t.string :recipient_postal_code
      t.string :recipient_address
      t.string :subject
      t.string :proviso
      t.text :notes
      t.boolean :tax_inclusive, default: false, null: false
      t.boolean :withholding, default: false, null: false
      t.references :source_document, foreign_key: { to_table: :documents }
      t.references :revenue, foreign_key: { on_delete: :nullify }
      t.timestamps
      t.index [ :kind, :number ], unique: true
    end

    create_table :document_lines do |t|
      t.references :document, null: false, foreign_key: true
      t.integer :position, default: 0, null: false
      t.string :description, null: false
      t.decimal :quantity, precision: 10, scale: 2, default: 1, null: false
      t.integer :unit_price, null: false
      t.integer :tax_rate, default: 0, null: false
      t.timestamps
    end
  end
end
