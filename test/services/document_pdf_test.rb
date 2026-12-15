# frozen_string_literal: true

require "test_helper"
require "pdf/reader"

class DocumentPdfTest < ActiveSupport::TestCase
  setup do
    @profile = book.create_business_profile!(trade_name: "山田デザイン事務所", name: "山田 太郎", registration_number: "T1234567890123")
    book.business_addresses.create!(postal_code: "150-0001", address: "東京都渋谷区1-2-3")
    book.bank_accounts.create!(bank_name: "みずほ銀行", branch: "渋谷支店", number: "7654321", holder: "ヤマダ タロウ")
    @client = book.clients.create!(name: "株式会社テックコープ", honorific: :onchu)
    @document = book.documents.new(client: @client, issued_on: Date.new(2030, 6, 30), transacted_on: Date.new(2030, 5, 31),
                             due_on: Date.new(2030, 7, 31), subject: "サイト制作", notes: "よろしくお願いいたします。")
    @document.lines.build(description: "ウェブデザイン制作", unit: "式", unit_price: 1_200_000)
    @document.lines.build(description: "お茶菓子", quantity: 3, unit_price: 1_280, tax_rate: :reduced)
    @document.save!
  end

  test "the line table has a 単位 column" do
    runs = text_of(DocumentPdf.new(@document).render).lines(chomp: true)

    assert_equal [ "品目", "数量", "単位", "単価 (税抜)", "税率", "金額" ], runs[runs.index("品目"), 6]
    assert_equal [ "ウェブデザイン制作", "1", "式", "¥1,200,000", "10%", "¥1,200,000" ], runs[runs.index("ウェブデザイン制作"), 6]
  end

  test "an issued invoice is a valid PDF carrying what a 適格請求書 needs" do
    @document.issue!
    data = @document.pdf.download
    assert data.start_with?("%PDF-")

    assert_equal 1, PDF::Reader.new(StringIO.new(data)).page_count
    text = text_of(data)

    # 10%: 1,200,000 + 120,000; 8%: 3,840 + 307 (307.2 → 307)
    [ "請　求　書", "INV-2030-001", "株式会社テックコープ 御中", "山田デザイン事務所", "登録番号 T1234567890123",
      "2030年6月30日", "取引日 2030年5月31日", "2030年7月31日", "ウェブデザイン制作", "お茶菓子 ※", "軽減税率",
      "¥1,200,000", "¥120,000", "¥3,840", "¥307", "¥1,324,147", "〒150-0001", "東京都渋谷区1-2-3",
      "みずほ銀行　渋谷支店　普通　7654321", "口座名義　ヤマダ タロウ", "よろしくお願いいたします。" ].each do |expected|
      assert_includes text, expected
    end
    assert_not_includes text.lines(chomp: true), "書" # no 下書き watermark
  end

  test "a document is the same Japanese document in every language its author might read" do
    japanese = text_of(DocumentPdf.new(@document).render)

    I18n.available_locales.each do |locale|
      I18n.with_locale(locale) { assert_equal japanese, text_of(DocumentPdf.new(@document).render), "drawn while reading #{locale}" }
    end
    assert_no_match(/[蓝报销经费账单发开]/, japanese) # no Simplified Chinese crept in
  end

  test "a document written by someone who reads English is the same Japanese document" do
    japanese = text_of(DocumentPdf.new(@document).render)

    I18n.with_locale(:en) do
      assert_equal "Invoice", @document.kind_label # the interface's name for it
      assert_equal japanese, text_of(DocumentPdf.new(@document).render)

      @document.issue!
    end

    assert_equal "御中", @document.recipient_honorific
    issued = text_of(@document.pdf.download)
    [ "請　求　書", "株式会社テックコープ 御中", "登録番号 T1234567890123", "2030年6月30日", "単価 (税抜)", "軽減税率", "普通", "¥1,324,147" ].each do |expected|
      assert_includes issued, expected
    end
    assert_no_match(/Invoice|Receipt|Ordinary|Qualified|Subtotal|Total|Due|Bank/i, issued)
  end

  test "without a registration number it's a plain invoice with no number line" do
    @profile.update!(registration_number: nil)

    text = text_of(DocumentPdf.new(@document).render)

    assert_not_includes text, "登録番号"
    assert_includes text, "山田デザイン事務所"
  end

  test "it prints the address and bank account the document picked, not the book's defaults" do
    office = book.business_addresses.create!(label: "事務所", postal_code: "105-0001", address: "東京都港区4-5-6")
    net = book.bank_accounts.create!(label: "ネット", bank_name: "ネット銀行", number: "1111111", account_type: :checking)
    @document.update!(business_address: office, bank_account: net)

    text = text_of(DocumentPdf.new(@document).render)

    [ "〒105-0001", "東京都港区4-5-6", "ネット銀行　当座　1111111" ].each { |expected| assert_includes text, expected }
    [ "東京都渋谷区1-2-3", "みずほ銀行" ].each { |unexpected| assert_not_includes text, unexpected }
    assert_empty text.lines(chomp: true) & [ "事務所", "ネット" ] # the labels aren't printed
  end

  test "an issued document drawn again is the one that was issued, whatever the settings have become" do
    @document.issue!
    issued = text_of(@document.pdf.download)

    @profile.update!(trade_name: "改名事務所", registration_number: nil)
    book.business_addresses.default.update!(address: "大阪府大阪市7-8-9")
    book.bank_accounts.default.destroy!
    book.bank_accounts.create!(bank_name: "ネット銀行", number: "1111111")

    assert_equal issued, text_of(DocumentPdf.new(@document.reload).render) # as the demo draws it, having stored no file
  end

  test "a draft is watermarked, and withholding is shown as a deduction" do
    @document.update!(withholding: true)

    text = text_of(DocumentPdf.new(@document).render)

    assert_includes text.lines(chomp: true), "書" # the 下書き watermark, one rotated character at a time
    # 1,203,840 before tax: 102,100 + 203,840 × 20.42% (41,624.1 → 41,624) = 143,724
    assert_includes text, "-¥143,724"
    assert_includes text, "¥1,180,423" # 1,324,147 − 143,724
  end

  test "a receipt says 領収書, prints its proviso and leaves the bank details out" do
    receipt = book.documents.new(kind: :receipt, client: @client, issued_on: Date.new(2030, 7, 31), proviso: "サイト制作費として")
    receipt.lines.build(description: "ウェブデザイン制作", unit_price: 1_200_000)
    receipt.save!

    text = text_of(DocumentPdf.new(receipt).render)

    [ "領　収　書", "REC-2030-001", "領収金額", "但し　サイト制作費として", "¥1,320,000" ].each { |expected| assert_includes text, expected }
    assert_not_includes text, "みずほ銀行"
  end

  private

  # Each piece of text as it was drawn, one per line. (Page#text rebuilds the
  # layout by position and garbles the columns.)
  def text_of(data)
    PDF::Reader.new(StringIO.new(data)).pages.flat_map do |page|
      PDF::Reader::PageTextReceiver.new.tap { |receiver| page.walk(receiver) }.runs.map(&:text)
    end.join("\n")
  end
end
