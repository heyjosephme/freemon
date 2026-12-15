# frozen_string_literal: true

require "test_helper"

class DocumentTest < ActiveSupport::TestCase
  setup do
    @profile = book.create_business_profile!(trade_name: "テスト事務所", registration_number: "T1234567890123")
    @client = book.clients.create!(name: "株式会社テスト", honorific: :onchu, address: "東京都千代田区1-1")
  end

  test "numbers run per kind and per year" do
    assert_equal "INV-2030-001", Document.next_number(:invoice, 2030)

    first = create_document(issued_on: Date.new(2030, 3, 1))
    assert_equal "INV-2030-001", first.number
    assert_equal "INV-2030-002", create_document(issued_on: Date.new(2030, 4, 1)).number

    # Receipts and other years count on their own.
    assert_equal "REC-2030-001", create_document(kind: :receipt, issued_on: Date.new(2030, 4, 1)).number
    assert_equal "INV-2031-001", create_document(issued_on: Date.new(2031, 1, 5)).number
  end

  test "the next number follows the highest one, and ignores numbers typed in another form" do
    create_document(number: "INV-2030-007", issued_on: Date.new(2030, 1, 1))
    create_document(number: "2030-山田-A", issued_on: Date.new(2030, 1, 2))

    assert_equal "INV-2030-008", Document.next_number(:invoice, 2030)
  end

  test "a number is unique within its kind" do
    create_document(number: "X-1")

    duplicate = build_document(number: "X-1")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:number], "すでに使われています"
    assert build_document(kind: :receipt, number: "X-1").valid?
  end

  test "a document needs a client, a line and a positive total" do
    assert_includes book.documents.new(issued_on: Date.new(2030, 1, 1)).tap(&:valid?).errors[:client], "選択してください"
    assert_includes book.documents.new(client: @client, issued_on: Date.new(2030, 1, 1)).tap(&:valid?).errors[:base], "明細を1行以上入力してください"

    free = book.documents.new(client: @client, issued_on: Date.new(2030, 1, 1))
    free.lines.build(description: "サービス", unit_price: 0)
    assert_includes free.tap(&:valid?).errors[:base], "合計が1円以上になるようにしてください"
  end

  test "issuing stores the PDF and keeps the recipient as they were" do
    document = create_document
    document.issue!

    assert document.issued?
    assert document.pdf.attached?
    assert_equal "#{document.number}.pdf", document.pdf.filename.to_s
    assert document.pdf.download.start_with?("%PDF-")

    @client.update!(name: "改名株式会社")
    assert_equal "株式会社テスト", document.reload.recipient.name
    assert_equal "御中", document.recipient.honorific
  end

  test "a draft prints the book's settings as they are now, with the default address and bank account" do
    document = create_document
    assert_nil document.issuer.address
    assert_nil document.issuer.bank

    home = book.business_addresses.create!(postal_code: "150-0001", address: "東京都渋谷区1-2-3")
    bank = book.bank_accounts.create!(bank_name: "みずほ銀行", branch: "渋谷支店", number: "7654321", holder: "ヤマダ タロウ")
    @profile.update!(trade_name: "新しい屋号")

    issuer = document.reload.issuer
    assert_equal [ "新しい屋号", "150-0001", "東京都渋谷区1-2-3" ], [ issuer.trade_name, issuer.postal_code, issuer.address ]
    assert_equal "みずほ銀行　渋谷支店　普通　7654321", issuer.bank.summary
    assert_equal "ヤマダ タロウ", issuer.bank.holder

    # Another default is what the draft prints next; one picked for it stays picked.
    office = book.business_addresses.create!(address: "東京都港区4-5-6", is_default: true)
    assert_equal "東京都港区4-5-6", document.reload.issuer.address
    document.update!(business_address: home, bank_account: book.bank_accounts.create!(bank_name: "ネット銀行", number: "1111111", account_type: :checking))
    assert_equal [ "東京都渋谷区1-2-3", "ネット銀行　当座　1111111" ], [ document.issuer.address, document.issuer.bank.summary ]
    assert_equal [ office, bank ], [ book.business_addresses.default, book.bank_accounts.default ]

    # Deleting what it picked puts it back on the defaults.
    home.destroy!
    document.bank_account.destroy!
    assert_equal [ "東京都港区4-5-6", "みずほ銀行　渋谷支店　普通　7654321" ], [ document.reload.issuer.address, document.issuer.bank.summary ]
  end

  test "a 領収書 has no 振込先, and neither has a 請求書 whose bank account lacks a number" do
    book.bank_accounts.create!(bank_name: "みずほ銀行", number: "7654321")
    assert_nil create_document(kind: :receipt).issuer.bank

    book.bank_accounts.default.update_columns(number: nil) # as a row moved from an older profile can be
    assert_nil create_document.issuer.bank
  end

  test "an issued document keeps the issuer it was issued with, whatever the settings become" do
    home = book.business_addresses.create!(postal_code: "150-0001", address: "東京都渋谷区1-2-3")
    bank = book.bank_accounts.create!(bank_name: "みずほ銀行", branch: "渋谷支店", number: "7654321", holder: "ヤマダ タロウ")
    @profile.update!(name: "山田 太郎", phone: "03-1234-5678", email: "taro@example.com")
    document = create_document
    document.issue!
    as_issued = document.reload.issuer
    row = document.attributes

    @profile.update!(trade_name: "改名事務所", name: "山田 花子", phone: "090-0000-0000", email: "hanako@example.com", registration_number: nil)
    home.update!(address: "大阪府大阪市7-8-9")
    bank.update!(bank_name: "別の銀行", number: "0000000")
    book.business_addresses.create!(address: "東京都港区4-5-6", is_default: true)
    book.bank_accounts.create!(bank_name: "ネット銀行", number: "1111111", is_default: true)

    assert_equal as_issued, document.reload.issuer
    assert_equal [ "テスト事務所", "山田 太郎", "150-0001", "東京都渋谷区1-2-3", "03-1234-5678", "taro@example.com", "T1234567890123" ],
                 as_issued.to_h.values_at(:trade_name, :name, :postal_code, :address, :phone, :email, :registration_number)
    assert_equal [ "みずほ銀行", "渋谷支店", "普通", "7654321", "ヤマダ タロウ" ], as_issued.bank.to_h.values

    # Deleting them leaves the document's own copy; only its links go.
    home.destroy!
    bank.destroy!
    assert_equal as_issued, document.reload.issuer
    assert_equal row.except("business_address_id", "bank_account_id"), document.attributes.except("business_address_id", "bank_account_id")

    # A copy is a new draft, on today's settings.
    copy = Document.copy_of(document)
    assert_equal [ "改名事務所", "東京都港区4-5-6", "ネット銀行" ], [ copy.issuer.trade_name, copy.issuer.address, copy.issuer.bank.bank_name ]
    assert_equal [ nil, nil ], [ copy.business_address_id, copy.bank_account_id ]
  end

  test "issuing records the address and bank account picked on the form, not the defaults" do
    book.business_addresses.create!(address: "東京都渋谷区1-2-3")
    book.bank_accounts.create!(bank_name: "みずほ銀行", number: "7654321")
    office = book.business_addresses.create!(address: "東京都港区4-5-6")
    net = book.bank_accounts.create!(bank_name: "ネット銀行", number: "1111111")

    document = create_document(business_address: office, bank_account: net)
    document.issue!

    assert_equal [ "東京都港区4-5-6", "ネット銀行" ], [ document.reload.issuer.address, document.issuer.bank.bank_name ]
    assert_equal [ "東京都渋谷区1-2-3", "みずほ銀行" ], [ book.business_addresses.default.address, book.bank_accounts.default.bank_name ]
  end

  test "issuing needs a business profile" do
    BusinessProfile.delete_all
    document = create_document

    assert_raises(Document::NotIssuable) { document.issue! }
    assert document.reload.draft?
  end

  test "an issued document's content and lines can't change, and it can't be deleted" do
    document = create_document
    document.issue!

    assert_not document.update(subject: "書き換え")
    assert_includes document.errors[:base], "発行済みの書類は変更できません"
    assert_raises(ActiveRecord::ReadOnlyRecord) { document.lines.first.update!(unit_price: 1) }
    assert_raises(ActiveRecord::ReadOnlyRecord) { document.lines.create!(description: "追加", unit_price: 1) }
    assert_raises(ActiveRecord::ReadOnlyRecord) { document.lines.first.destroy }
    assert_not document.destroy
    assert_equal 100_000, document.reload.lines.sole.unit_price
    assert_nil document.subject
  end

  test "registering revenue files the tax-inclusive total before withholding under the issue date's year" do
    fiscal_year = book.fiscal_years.create!(year: 2030)
    document = create_document(issued_on: Date.new(2030, 6, 30), withholding: true)
    document.issue!

    revenue = document.register_revenue!

    assert_equal fiscal_year, revenue.fiscal_year
    assert_equal "株式会社テスト", revenue.client_name
    assert_equal 110_000, revenue.amount # 100,000 + 10%; the ¥10,210 withheld isn't taken off the sale
    assert_equal 10_210, revenue.withholding_tax # 100,000 × 10.21%
    assert_equal 99_790, revenue.received_amount
    assert_equal Date.new(2030, 6, 30), revenue.date
    assert_equal [ "#{document.number}.pdf" ], revenue.invoices.map { |file| file.filename.to_s }
    assert_not_equal document.pdf.blob, revenue.invoices.first.blob # a copy
    assert_equal document, revenue.document
    assert_equal revenue, document.reload.revenue
  end

  test "registering revenue carries 源泉徴収 above ¥1,000,000, and none when the document has none" do
    book.fiscal_years.create!(year: 2030)
    large = build_document(withholding: true)
    large.lines.first.unit_price = 1_500_000
    large.save!
    large.issue!
    plain = create_document.tap(&:issue!)

    revenue = large.register_revenue!
    assert_equal 1_650_000, revenue.amount
    assert_equal 204_200, revenue.withholding_tax # 102,100 + 500,000 × 20.42% (102,100)
    assert_equal 0, plain.register_revenue!.withholding_tax
  end

  test "a document registers once, and again only after its revenue is deleted" do
    book.fiscal_years.create!(year: 2030)
    document = create_document(issued_on: Date.new(2030, 6, 30))
    document.issue!
    revenue = document.register_revenue!

    assert_not document.revenue_registrable?
    assert_raises(Document::NotRegistrable) { document.register_revenue! }
    assert_equal 1, Revenue.count

    revenue.destroy
    assert document.reload.revenue_registrable?
    assert document.pdf.attached?
    assert_difference("Revenue.count", 1) { document.register_revenue! }
  end

  test "registering revenue says which fiscal year is missing instead of creating it" do
    document = create_document(issued_on: Date.new(2031, 1, 10))
    document.issue!

    error = assert_raises(Document::MissingFiscalYear) { document.register_revenue! }
    assert_equal 2031, error.year
    assert_not FiscalYear.exists?(year: 2031)
    assert_not Revenue.exists?
  end

  test "drafts, receipts and voided documents can't be registered as revenue" do
    book.fiscal_years.create!(year: 2030)
    draft = create_document
    receipt = create_document(kind: :receipt).tap(&:issue!)
    voided = create_document.tap(&:issue!).tap(&:void!)

    [ draft, receipt, voided ].each { |document| assert_raises(Document::NotRegistrable) { document.register_revenue! } }
    assert_not Revenue.exists?
  end

  test "an issued document can be voided, but not while it's registered as revenue" do
    book.fiscal_years.create!(year: 2030)
    document = create_document
    assert_raises(Document::NotVoidable) { document.void! } # still a draft

    document.issue!
    revenue = document.register_revenue!
    assert_raises(Document::NotVoidable) { document.void! }

    revenue.destroy
    document.reload.void!
    assert document.void?
  end

  test "a receipt made from an invoice copies its client, lines and tax settings" do
    invoice = create_document(subject: "サイト制作", tax_inclusive: true, withholding: true)
    invoice.lines.create!(description: "お茶", quantity: "2.5", unit: "個", unit_price: 108, tax_rate: :reduced)
    invoice.issue!

    receipt = Document.receipt_from(invoice.reload, issued_on: Date.new(2030, 7, 31))
    receipt.save!

    assert receipt.receipt?
    assert receipt.draft?
    assert_equal "REC-2030-001", receipt.number
    assert_equal invoice, receipt.source_document
    assert_equal "サイト制作として", receipt.proviso
    assert_equal invoice.totals.amount_due, receipt.totals.amount_due
    assert_equal [ [ "制作費", 1, nil, 100_000, "standard" ], [ "お茶", 2.5, "個", 108, "reduced" ] ],
                 receipt.lines.map { |line| [ line.description, line.quantity, line.unit, line.unit_price, line.tax_rate ] }
  end

  test "the registration number is T and thirteen digits, when given" do
    assert @profile.update(registration_number: "")
    assert_nil @profile.registration_number
    assert @profile.update(registration_number: "t1234567890123")
    assert_equal "T1234567890123", @profile.registration_number
    assert_not @profile.update(registration_number: "T12345")
    assert_not @profile.update(registration_number: "1234567890123")
    assert_not BusinessProfile.new(book: book, phone: "03-1234-5678").valid? # neither 屋号 nor 氏名
  end

  test "a client with documents can't be deleted" do
    create_document

    assert_not @client.destroy
    assert Client.exists?(@client.id)
  end


  test "a copy is next month's draft: dates and written months a month later, the rest as it was" do
    source = build_document(issued_on: Date.new(2030, 11, 30), transacted_on: Date.new(2030, 11, 15), due_on: Date.new(2030, 12, 31),
                            subject: "開発業務委託 (11月分)", notes: "いつもありがとうございます。", tax_inclusive: true, withholding: true)
    source.lines.first.assign_attributes(description: "開発 2030年11月分", quantity: 152.5, unit: "時間", unit_price: 5_500)
    source.lines.build(description: "12月分 サーバー費 (3月末まで)", unit_price: 3_300, tax_rate: :reduced)
    source.save!
    source.issue!

    copy = Document.copy_of(source)

    assert copy.new_record?
    assert copy.draft?
    assert copy.invoice?
    assert_nil copy.number # assigned when the form is built or on save
    assert_equal @client, copy.client
    assert_equal [ Date.new(2030, 12, 31), Date.new(2030, 12, 15), Date.new(2031, 1, 31) ], [ copy.issued_on, copy.transacted_on, copy.due_on ]
    assert_equal "開発業務委託 (12月分)", copy.subject
    assert_equal [ "いつもありがとうございます。", true, true ], [ copy.notes, copy.tax_inclusive, copy.withholding ]
    assert_equal [ [ "開発 2030年12月分", 152.5, "時間", 5_500, "standard" ], [ "1月分 サーバー費 (3月末まで)", 1, nil, 3_300, "reduced" ] ],
                 copy.lines.map { |line| [ line.description, line.quantity, line.unit, line.unit_price, line.tax_rate ] }
    assert_nil copy.source_document
    assert_nil copy.recipient_name
    assert_not copy.pdf.attached?

    copy.save!
    assert_equal "INV-2030-002", copy.number
    assert_equal [ "開発業務委託 (11月分)", Date.new(2030, 11, 30), 2 ], [ source.reload.subject, source.issued_on, source.lines.count ]
    assert_equal 4, DocumentLine.count # its own lines, not the original's
  end

  test "a receipt copies as a receipt with its proviso advanced; a year-end copy takes next year's number" do
    receipt = create_document(kind: :receipt, issued_on: Date.new(2030, 12, 31), proviso: "2030年12月分 顧問料として")

    copy = Document.copy_of(receipt)
    assert copy.receipt?
    assert_equal Date.new(2031, 1, 31), copy.issued_on
    assert_equal "2031年1月分 顧問料として", copy.proviso
    assert_nil copy.transacted_on
    assert_nil copy.due_on

    copy.save!
    assert_equal "REC-2031-001", copy.number
  end

  test "a copy of an invoice without a due date takes one from the client's 支払条件" do
    @client.update!(payment_terms: :end_of_next_month)
    source = create_document(issued_on: Date.new(2030, 6, 15))

    assert_equal Date.new(2030, 8, 31), Document.copy_of(source).due_on # issued 7/15, 翌月末

    source.update!(due_on: Date.new(2030, 6, 20))
    assert_equal Date.new(2030, 7, 20), Document.copy_of(source).due_on # its own date a month later wins
  end

  private

  def build_document(**attributes)
    book.documents.new(client: @client, issued_on: Date.new(2030, 6, 30), **attributes).tap do |document|
      document.lines.build(description: "制作費", unit_price: 100_000)
    end
  end

  def create_document(**attributes) = build_document(**attributes).tap(&:save!)
end
