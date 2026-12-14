# frozen_string_literal: true

# Builds the sample books behind test/fixtures/files/books_migration/*.sql: a
# single-user database from before books existed, with one of everything the
# move into a book has to carry. It was run once per schema, with the code of
# that time, against an empty development database:
#
#   bin/rails db:schema:load
#   bin/rails runner test/support/books_migration/build_snapshot.rb
#   sqlite3 storage/development.sqlite3 .dump > before_<schema version>.sql
#
#   before_20261121024040.sql  at b16e24e, the schema the personal instance had
#   before_20261213070000.sql  at 0234246, the last schema without books
#
# It only uses what both of those commits have, and adds 請求書 and receipt
# scans where the classes exist. It isn't run by the suite and won't run on
# today's code: the dumps are the fixture.

require "active_support/testing/time_helpers"
include ActiveSupport::Testing::TimeHelpers

SAMPLE_PDF = "%SAMPLE_PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n"

travel_to Time.zone.local(2026, 11, 20, 10, 0, 0) do
  # The chart of accounts, then the demo's sample data: 2025 complete, 2026 to October.
  load Rails.root.join("db/seeds.rb")
  Freemon::Demo.seed_sample_data(today: Date.current) if FiscalYear.none?

  # An earlier year created after the others, deducting 消費税 when it's paid.
  early = FiscalYear.create!(year: 2024, filing_type: :blue_10, consumption_tax_timing: :when_paid)
  early.create_salary_income!(gross_salary: 4_200_000, tax_withheld: 98_000, social_insurance: 610_000)
  early.deductions.create!(deduction_type: :furusato, amount: 30_000)
  1.upto(12) { |month| early.revenues.create!(client_name: "株式会社テックコープ", amount: 990_000, date: Date.new(2024, month, 25)) }
  early.expenses.create!(description: "自宅兼事務所の家賃", amount: 1_440_000, category: :office, business_ratio: 35,
                         invoice_eligible: false, purchase_channel: :online, date: Date.new(2024, 1, 31))
  early.expenses.create!(description: "サーバー", amount: 660_000, category: :equipment, kind: :asset,
                         accounting_method: :normal_depreciation, useful_life: 5, business_ratio: 90,
                         invoice_eligible: true, date: Date.new(2024, 7, 12))
  early.expenses.create!(description: "椅子", amount: 132_000, category: :equipment, kind: :asset,
                         accounting_method: :lump_sum_3_year, invoice_eligible: true, date: Date.new(2024, 11, 2))

  # A journal entry typed in by hand.
  manual = FiscalYear.find_by!(year: 2025).journal_entries.build(date: Date.new(2025, 4, 1), description: "開業資金の入金")
  manual.lines.build(account: Account.find_by!(code: "102"), side: :debit, amount: 500_000)
  manual.lines.build(account: Account.find_by!(code: "290"), side: :credit, amount: 500_000)
  manual.save!

  # A skipped 定期経費 month, and files on an expense and on a revenue.
  RecurringExpense.find_by!(description: "電気代").skip!(Date.new(2026, 11, 1))
  Expense.find_by!(description: "技術書", date: Date.new(2025, 5, 15))
         .receipts.attach(io: StringIO.new(SAMPLE_PDF), filename: "receipt.pdf", content_type: "application/pdf")
  Revenue.where(date: Date.new(2025, 3, 31)).first!
         .invoices.attach(io: StringIO.new(SAMPLE_PDF), filename: "invoice.pdf", content_type: "application/pdf")

  if defined?(Document)
    # Demo.seed_sample_data left an issued 請求書 (linked to its sale) and a draft.
    client = Client.order(:id).first
    billed = Document.new(client: client, issued_on: Date.new(2026, 9, 30), subject: "追加開発 (9月分)", withholding: true)
    billed.lines.build(description: "追加開発", quantity: 12.5, unit_price: 8_000)
    billed.save!
    billed.issue!
    billed.register_revenue!
    Document.receipt_from(billed, issued_on: Date.new(2026, 10, 20)).tap(&:save!).issue!

    void = Document.new(client: client, issued_on: Date.new(2026, 8, 31), subject: "取り消した請求")
    void.lines.build(description: "作業", unit_price: 30_000)
    void.save!
    void.issue!
    void.void!
  end

  if defined?(ReceiptScan)
    scan = ReceiptScan.new(original_filename: "receipt.pdf", content_type: "application/pdf", byte_size: SAMPLE_PDF.bytesize,
                           sha256: Digest::SHA256.hexdigest(SAMPLE_PDF), status: :extracted, image_type: "receipt",
                           provider: "fake", model: "fake", effort: "medium", prompt_version: "1",
                           raw_response: { "id" => "msg_snapshot" }, input_tokens: 1200, output_tokens: 300,
                           duration_ms: 900, stop_reason: "end_turn")
    scan.items.build(position: 0, extracted: { "total" => 12_000 }, checks: { "total" => { "status" => "ok", "reason" => nil } },
                     expense: Expense.find_by!(description: "技術書", date: Date.new(2025, 5, 15)))
    scan.original.attach(io: StringIO.new(SAMPLE_PDF), filename: "receipt.pdf", content_type: "application/pdf")
    scan.save!
  end
end

puts "years #{FiscalYear.order(:year).pluck(:year).inspect}, expenses #{Expense.count}, revenues #{Revenue.count}, " \
     "journal entries #{JournalEntry.count}, attachments #{ActiveStorage::Attachment.count}"
