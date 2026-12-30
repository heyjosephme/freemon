# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_30_120000) do
  create_table "accounts", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "name_en"
    t.integer "account_type", null: false
    t.boolean "system_default", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "book_id", null: false
    t.index ["book_id", "code"], name: "index_accounts_on_book_id_and_code", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "bank_accounts", force: :cascade do |t|
    t.integer "book_id", null: false
    t.string "label"
    t.string "bank_name"
    t.string "branch"
    t.integer "account_type", default: 0, null: false
    t.string "number"
    t.string "holder"
    t.boolean "is_default", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "account_id"
    t.index ["account_id"], name: "index_bank_accounts_on_account_id", unique: true
    t.index ["book_id"], name: "index_bank_accounts_on_book_id"
    t.index ["book_id"], name: "index_bank_accounts_on_default_per_book", unique: true, where: "is_default"
  end

  create_table "books", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "name", null: false
    t.integer "entity_type", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "received_notice", default: false, null: false
    t.date "bank_ledgers_since"
    t.boolean "cash_managed", default: false, null: false
    t.integer "next_entry_number", default: 1, null: false
    t.index ["user_id"], name: "index_books_on_user_id"
  end

  create_table "business_addresses", force: :cascade do |t|
    t.integer "book_id", null: false
    t.string "label"
    t.string "postal_code"
    t.string "address"
    t.boolean "is_default", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["book_id"], name: "index_business_addresses_on_book_id"
    t.index ["book_id"], name: "index_business_addresses_on_default_per_book", unique: true, where: "is_default"
  end

  create_table "business_profiles", force: :cascade do |t|
    t.string "trade_name"
    t.string "name"
    t.string "phone"
    t.string "email"
    t.string "registration_number"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "book_id", null: false
    t.date "registered_on"
    t.index ["book_id"], name: "index_business_profiles_on_book_id", unique: true
  end

  create_table "clients", force: :cascade do |t|
    t.string "name", null: false
    t.integer "honorific", default: 0, null: false
    t.string "postal_code"
    t.string "address"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "payment_terms"
    t.integer "book_id", null: false
    t.index ["book_id"], name: "index_clients_on_book_id"
  end

  create_table "deductions", force: :cascade do |t|
    t.integer "fiscal_year_id", null: false
    t.integer "deduction_type", null: false
    t.integer "amount", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["fiscal_year_id"], name: "index_deductions_on_fiscal_year_id"
  end

  create_table "document_lines", force: :cascade do |t|
    t.integer "document_id", null: false
    t.integer "position", default: 0, null: false
    t.string "description", null: false
    t.decimal "quantity", precision: 10, scale: 2, default: "1.0", null: false
    t.integer "unit_price", null: false
    t.integer "tax_rate", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "unit"
    t.index ["document_id"], name: "index_document_lines_on_document_id"
  end

  create_table "documents", force: :cascade do |t|
    t.integer "kind", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.string "number", null: false
    t.date "issued_on", null: false
    t.date "transacted_on"
    t.date "due_on"
    t.integer "client_id", null: false
    t.string "recipient_name"
    t.string "recipient_honorific"
    t.string "recipient_postal_code"
    t.string "recipient_address"
    t.string "subject"
    t.string "proviso"
    t.text "notes"
    t.boolean "tax_inclusive", default: false, null: false
    t.boolean "withholding", default: false, null: false
    t.integer "source_document_id"
    t.integer "revenue_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "book_id", null: false
    t.integer "business_address_id"
    t.integer "bank_account_id"
    t.string "issuer_trade_name"
    t.string "issuer_name"
    t.string "issuer_postal_code"
    t.string "issuer_address"
    t.string "issuer_phone"
    t.string "issuer_email"
    t.string "issuer_registration_number"
    t.string "issuer_bank_name"
    t.string "issuer_bank_branch"
    t.string "issuer_bank_account_type"
    t.string "issuer_bank_account_number"
    t.string "issuer_bank_account_holder"
    t.index ["bank_account_id"], name: "index_documents_on_bank_account_id"
    t.index ["book_id", "kind", "number"], name: "index_documents_on_book_id_and_kind_and_number", unique: true
    t.index ["business_address_id"], name: "index_documents_on_business_address_id"
    t.index ["client_id"], name: "index_documents_on_client_id"
    t.index ["revenue_id"], name: "index_documents_on_revenue_id"
    t.index ["source_document_id"], name: "index_documents_on_source_document_id"
  end

  create_table "expenses", force: :cascade do |t|
    t.integer "fiscal_year_id", null: false
    t.string "description", null: false
    t.integer "amount", null: false
    t.integer "category", default: 6, null: false
    t.integer "business_ratio", default: 100, null: false
    t.boolean "invoice_eligible"
    t.date "date", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "purchase_channel", default: 0, null: false
    t.integer "kind", default: 0, null: false
    t.integer "accounting_method"
    t.integer "useful_life"
    t.integer "recurring_expense_id"
    t.date "recurring_month"
    t.integer "payment_account_id"
    t.string "payee"
    t.index ["fiscal_year_id"], name: "index_expenses_on_fiscal_year_id"
    t.index ["payment_account_id"], name: "index_expenses_on_payment_account_id"
    t.index ["recurring_expense_id", "recurring_month"], name: "index_expenses_on_recurring_expense_id_and_recurring_month", unique: true
  end

  create_table "fiscal_years", force: :cascade do |t|
    t.integer "year", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "business_profit_target"
    t.integer "consumption_tax_timing", default: 0, null: false
    t.integer "book_id", null: false
    t.boolean "blue_return", default: true, null: false
    t.integer "bookkeeping", default: 0, null: false
    t.integer "submission", default: 0, null: false
    t.integer "consumption_tax_method"
    t.integer "simplified_business_class"
    t.index ["book_id", "year"], name: "index_fiscal_years_on_book_id_and_year", unique: true
  end

  create_table "journal_entries", force: :cascade do |t|
    t.integer "fiscal_year_id", null: false
    t.date "date", null: false
    t.string "description", null: false
    t.string "source_type"
    t.integer "source_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "role"
    t.integer "number"
    t.datetime "entered_at"
    t.index ["fiscal_year_id", "date"], name: "index_journal_entries_on_fiscal_year_id_and_date"
    t.index ["fiscal_year_id"], name: "index_journal_entries_on_fiscal_year_id"
    t.index ["number"], name: "index_journal_entries_on_number"
    t.index ["source_type", "source_id", "role"], name: "index_journal_entries_on_source_and_role", unique: true
    t.index ["source_type", "source_id"], name: "index_journal_entries_on_source_type_and_source_id"
  end

  create_table "journal_entry_lines", force: :cascade do |t|
    t.integer "journal_entry_id", null: false
    t.integer "account_id", null: false
    t.integer "side", null: false
    t.integer "amount", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_journal_entry_lines_on_account_id"
    t.index ["journal_entry_id"], name: "index_journal_entry_lines_on_journal_entry_id"
  end

  create_table "ledger_versions", force: :cascade do |t|
    t.integer "book_id", null: false
    t.string "record_type", null: false
    t.integer "record_number", null: false
    t.integer "version", null: false
    t.string "event", null: false
    t.datetime "recorded_at", default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.json "content", null: false
    t.string "source_type"
    t.integer "source_id"
    t.string "role"
    t.string "trigger_type"
    t.integer "trigger_id"
    t.string "trigger_event"
    t.integer "user_id"
    t.string "app_version"
    t.index ["book_id", "record_type", "record_number", "version"], name: "index_ledger_versions_on_record_and_version", unique: true
    t.check_constraint "event IN ('baseline', 'created', 'corrected', 'deleted')", name: "ledger_versions_event"
  end

  create_table "receipt_scan_items", force: :cascade do |t|
    t.integer "receipt_scan_id", null: false
    t.integer "position", null: false
    t.json "extracted", null: false
    t.json "checks", null: false
    t.json "confirmed"
    t.datetime "confirmed_at"
    t.integer "expense_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expense_id"], name: "index_receipt_scan_items_on_expense_id"
    t.index ["receipt_scan_id", "position"], name: "index_receipt_scan_items_on_receipt_scan_id_and_position", unique: true
    t.index ["receipt_scan_id"], name: "index_receipt_scan_items_on_receipt_scan_id"
  end

  create_table "receipt_scans", force: :cascade do |t|
    t.string "original_filename", null: false
    t.string "content_type"
    t.integer "byte_size", null: false
    t.string "sha256", null: false
    t.integer "status", null: false
    t.string "failure_reason"
    t.string "image_type"
    t.string "provider"
    t.string "model"
    t.string "effort"
    t.string "prompt_version"
    t.json "raw_response"
    t.integer "input_tokens"
    t.integer "output_tokens"
    t.integer "duration_ms"
    t.string "stop_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "book_id", null: false
    t.index ["book_id", "sha256"], name: "index_receipt_scans_on_book_id_and_sha256"
  end

  create_table "recurring_expenses", force: :cascade do |t|
    t.string "description", null: false
    t.integer "category", default: 6, null: false
    t.integer "amount"
    t.integer "business_ratio", default: 100, null: false
    t.boolean "invoice_eligible"
    t.integer "purchase_channel", default: 1, null: false
    t.integer "interval_months", default: 1, null: false
    t.date "starts_on", null: false
    t.date "ends_on"
    t.json "skipped_months", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "book_id", null: false
    t.integer "payment_account_id"
    t.string "payee"
    t.index ["book_id"], name: "index_recurring_expenses_on_book_id"
    t.index ["payment_account_id"], name: "index_recurring_expenses_on_payment_account_id"
  end

  create_table "revenues", force: :cascade do |t|
    t.integer "fiscal_year_id", null: false
    t.string "client_name", null: false
    t.integer "amount", null: false
    t.date "date", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "withholding_tax", default: 0, null: false
    t.date "received_on"
    t.integer "deposit_account_id"
    t.index ["deposit_account_id"], name: "index_revenues_on_deposit_account_id"
    t.index ["fiscal_year_id"], name: "index_revenues_on_fiscal_year_id"
    t.index ["received_on"], name: "index_revenues_on_received_on"
  end

  create_table "salary_incomes", force: :cascade do |t|
    t.integer "fiscal_year_id", null: false
    t.integer "gross_salary", null: false
    t.integer "tax_withheld", null: false
    t.integer "social_insurance", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["fiscal_year_id"], name: "index_salary_incomes_on_fiscal_year_id", unique: true
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "book_id"
    t.index ["book_id"], name: "index_sessions_on_book_id"
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address", null: false
    t.string "password_digest", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "locale", default: "ja", null: false
    t.datetime "verified_at"
    t.string "display_name"
    t.string "unconfirmed_email_address"
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
  end

  add_foreign_key "accounts", "books"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "bank_accounts", "accounts"
  add_foreign_key "bank_accounts", "books"
  add_foreign_key "books", "users"
  add_foreign_key "business_addresses", "books"
  add_foreign_key "business_profiles", "books"
  add_foreign_key "clients", "books"
  add_foreign_key "deductions", "fiscal_years"
  add_foreign_key "document_lines", "documents"
  add_foreign_key "documents", "bank_accounts", on_delete: :nullify
  add_foreign_key "documents", "books"
  add_foreign_key "documents", "business_addresses", on_delete: :nullify
  add_foreign_key "documents", "clients"
  add_foreign_key "documents", "documents", column: "source_document_id"
  add_foreign_key "documents", "revenues", on_delete: :nullify
  add_foreign_key "expenses", "accounts", column: "payment_account_id"
  add_foreign_key "expenses", "fiscal_years"
  add_foreign_key "expenses", "recurring_expenses"
  add_foreign_key "fiscal_years", "books"
  add_foreign_key "journal_entries", "fiscal_years"
  add_foreign_key "journal_entry_lines", "accounts"
  add_foreign_key "journal_entry_lines", "journal_entries"
  add_foreign_key "ledger_versions", "books"
  add_foreign_key "receipt_scan_items", "expenses", on_delete: :nullify
  add_foreign_key "receipt_scan_items", "receipt_scans"
  add_foreign_key "receipt_scans", "books"
  add_foreign_key "recurring_expenses", "accounts", column: "payment_account_id"
  add_foreign_key "recurring_expenses", "books"
  add_foreign_key "revenues", "accounts", column: "deposit_account_id"
  add_foreign_key "revenues", "fiscal_years"
  add_foreign_key "salary_incomes", "fiscal_years"
  add_foreign_key "sessions", "books", on_delete: :nullify
  add_foreign_key "sessions", "users"
end
