# frozen_string_literal: true

require "application_system_test_case"

class DocumentsTest < ApplicationSystemTestCase
  setup { sign_in }

  # The forms work without JavaScript; rack_test submits them as rendered.
  driven_by :rack_test

  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2099, filing_type: :blue_65)
  end

  test "set up, create an invoice, issue it, open its PDF and register it as revenue once" do
    visit business_profile_path
    fill_in "屋号", with: "山田デザイン事務所"
    fill_in "インボイス登録番号", with: "T1234567890123"
    click_on "保存"
    assert_text "事業者情報を保存しました。"

    click_on "＋ 住所を追加"
    fill_in "郵便番号", with: "150-0001"
    fill_in "住所", with: "東京都渋谷区1-2-3"
    click_on "追加"
    assert_text "住所を追加しました。"
    click_on "＋ 振込先を追加"
    fill_in "銀行名", with: "みずほ銀行"
    fill_in "口座番号", with: "7654321"
    click_on "追加"
    assert_text "振込先を追加しました。"
    assert_selector "#bank-accounts li", text: "既定"

    visit new_client_path
    fill_in "名前", with: "株式会社テックコープ"
    click_on "追加"
    assert_text "取引先を追加しました。"

    visit documents_path
    click_on "＋ 請求書を作成"
    assert_field "番号", with: "INV-#{Date.current.year}-001"
    select "株式会社テックコープ", from: "取引先"
    fill_in "番号", with: "INV-2099-001"
    fill_in "発行日", with: "2099-06-30"
    fill_in "件名", with: "サイト制作"
    fill_in "document[lines_attributes][0][description]", with: "ウェブデザイン制作"
    fill_in "document[lines_attributes][0][unit_price]", with: "500000"
    fill_in "document[lines_attributes][1][description]", with: "お茶菓子"
    fill_in "document[lines_attributes][1][quantity]", with: "3"
    fill_in "document[lines_attributes][1][unit_price]", with: "1280"
    select "8% (軽減)", from: "document[lines_attributes][1][tax_rate]"
    click_on "下書きを保存"

    assert_text "下書きを保存しました。"
    document = Document.sole
    assert_equal 2, document.lines.count # the third, blank row wasn't saved
    # 500,000 + 50,000 and 3,840 + 307
    within("#document-totals") { assert_text "¥554,147" }
    assert_no_button "売上として登録"

    click_on "発行する"
    assert_text "請求書を発行しました。"
    assert document.reload.issued?
    assert document.pdf.attached?
    assert_no_link "編集"

    click_on "PDFを開く"
    assert_equal "application/pdf", page.response_headers["Content-Type"]
    assert page.body.start_with?("%PDF-")

    visit document_path(document)
    click_on "売上として登録"
    assert_text "売上として登録しました。"
    revenue = @fiscal_year.revenues.sole
    assert_equal [ "株式会社テックコープ", 554_147, Date.new(2099, 6, 30) ], [ revenue.client_name, revenue.amount, revenue.date ]
    assert_equal [ "INV-2099-001.pdf" ], revenue.invoices.map { |file| file.filename.to_s }

    # Registered: the button gives way to a link to the Revenue, and voiding is off.
    assert_no_button "売上として登録"
    assert_no_button "無効にする"
    click_on "売上として登録済み (2099年)"
    assert_field "取引先名", with: "株式会社テックコープ"

    # Issued documents don't open for editing.
    visit edit_document_path(document)
    assert_text "発行済みの書類は変更できません。"
    assert_current_path document_path(document)
  end

  test "a draft's saved line is removed with its 削除 checkbox, and a blank row takes a new one" do
    document = create_draft
    visit edit_document_path(document)

    check "削除"
    fill_in "document[lines_attributes][1][description]", with: "保守"
    fill_in "document[lines_attributes][1][unit_price]", with: "30000"
    check "単価は税込"
    click_on "下書きを保存"

    assert_text "下書きを保存しました。"
    assert_equal [ [ "保守", 30_000 ] ], document.reload.lines.map { |line| [ line.description, line.unit_price ] }
    within("#document-totals") { assert_text "¥30,000" }
  end

  test "a form that doesn't save says why and keeps what was typed" do
    book.clients.create!(name: "株式会社テックコープ")
    visit new_document_path(kind: :receipt)
    fill_in "document[lines_attributes][0][description]", with: "制作費"
    click_on "下書きを保存"

    assert_text "選択してください"
    assert_text "単価: 整数（円）で入力してください"
    assert_field "document[lines_attributes][0][description]", with: "制作費"
    assert_field "但し書き"
    assert_not Document.exists?
  end

  test "a receipt is made from an issued invoice, filled in from it" do
    book.create_business_profile!(name: "山田 太郎")
    invoice = create_draft(subject: "サイト制作")
    invoice.issue!

    visit document_path(invoice)
    click_on "領収書を作成"
    assert_field "番号", with: "REC-#{Date.current.year}-001"
    assert_field "但し書き", with: "サイト制作として"
    assert_field "document[lines_attributes][0][description]", with: "制作費"
    click_on "下書きを保存"

    receipt = Document.receipt.sole
    assert_equal invoice, receipt.source_document
    assert_equal 110_000, receipt.totals.total
    assert_link "請求書 #{invoice.number}"
  end

  private

  def create_draft(**attributes)
    client = book.clients.create!(name: "株式会社テックコープ")
    book.documents.new(client:, issued_on: Date.new(2099, 6, 30), **attributes).tap do |document|
      document.lines.build(description: "制作費", unit_price: 100_000)
      document.save!
    end
  end
end
