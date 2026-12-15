# frozen_string_literal: true

require "test_helper"
require "pdf/reader"

# 請求書・領収書 for someone who reads English: the pages, messages and preview
# hints are English, official terms keep their original, and the document
# itself (its PDF, 敬称, numbers) is the same Japanese document.
class DocumentsInEnglishTest < ActionDispatch::IntegrationTest
  setup do
    book.fiscal_years.create!(year: 2099)
    book.create_business_profile!(trade_name: "山田デザイン事務所", registration_number: "T1234567890123")
    @client = book.clients.create!(name: "株式会社テックコープ", payment_terms: :end_of_next_month)
    @document = book.documents.new(client: @client, issued_on: Date.new(2099, 6, 30), subject: "サイト制作", withholding: true)
    @document.lines.build(description: "制作費", unit_price: 100_000)
    @document.save!

    user.update!(locale: "en")
    sign_in
  end

  test "the list is in English, with the document's own number and client as they are" do
    get documents_url

    assert_select "html[lang=en]"
    assert_select "h1", text: "Invoices & receipts"
    assert_select "a", text: "＋ New invoice"
    assert_select "th", text: "Issue date"
    assert_select "td", text: "Invoice"
    assert_select "td", text: "Draft"
    assert_select "td a", text: "INV-2099-001"
    assert_select "td", text: "株式会社テックコープ"
    assert_select "td a[title='Duplicate for next month']", text: "Duplicate"
  end

  test "a document page is in English, an official term is followed by its original, and 敬称 is as printed" do
    get document_url(@document)

    assert_select "h1", text: "Invoice INV-2099-001"
    assert_select "dt", text: "Payment due"
    assert_select "dd", text: /株式会社テックコープ 御中/
    assert_select "th", text: "Unit price (before tax)"
    # 100,000 × 10.21%
    assert_select "#document-totals dt", text: "Tax withheld (源泉徴収税額)"
    assert_select "#document-totals dt span[lang=ja]", text: "源泉徴収税額"
    assert_select "#document-totals dt", text: "Consumption tax (消費税) 10%"
    assert_select "#document-totals dd", text: "-¥10,210"
    assert_select "#document-actions button[data-turbo-confirm=?]", "Issue invoice INV-2099-001? Once issued, its content can't be changed.", text: "Issue"
  end

  test "the form is in English and hands its script the text it shows" do
    get edit_document_url(@document)

    assert_select "h1", text: "Edit invoice"
    assert_select "label", text: "Client"
    assert_select "label", text: "Payment due"
    assert_select "label", text: "Deduct withholding (源泉徴収)"
    assert_select "label", text: "Qty"
    assert_select "option", text: "8% (reduced)"
    assert_select "input[type=submit][value='Save draft']"
    assert_select "div[data-controller=document-form][data-document-form-preview-failed-value=?]", "The preview couldn't be shown."
    assert_select "aside[aria-label='PDF preview']", text: "Preparing the preview…"

    get new_document_url(kind: "receipt")
    assert_select "h1", text: "New receipt"
    assert_select "label", text: "Payment description (但し書き)"
  end

  test "messages are in English" do
    post issue_document_url(@document)
    assert_equal "Invoice issued.", flash[:notice]

    post register_revenue_document_url(@document)
    assert_equal "Recorded as a sale.", flash[:notice]

    post void_document_url(@document)
    assert_equal "It has been recorded as a sale. Delete that sale first.", flash[:alert]

    other = book.documents.new(client: @client, issued_on: Date.new(2098, 6, 30))
    other.lines.build(description: "制作費", unit_price: 100_000)
    other.save!
    other.issue!
    post register_revenue_document_url(other)
    assert_equal "The year 2098 hasn't been started yet. Add the year, then record the sale.", flash[:alert]
  end

  test "the preview's hints are in English, as plain text" do
    post preview_documents_url, params: { document: { kind: "invoice", client_id: "", issued_on: "2099-07-31" } }

    assert_response :unprocessable_entity
    assert_equal "text/plain", response.media_type
    assert_equal "The preview appears here once you choose a client.", response.body

    post preview_documents_url, params: { document: { kind: "estimate", client_id: @client.id, issued_on: "2099-07-31" } }
    assert_equal "Please check what you have entered. The preview can't be shown.", response.body
  end

  test "clients and the business profile are in English, with what is printed left as it is" do
    get clients_url
    assert_select "h1", text: "Clients"
    assert_select "td", text: "株式会社テックコープ 御中"
    assert_select "td", text: "End of the following month"
    assert_select "button[data-turbo-confirm=?]", "Delete the client “株式会社テックコープ”?", text: "Delete"

    get edit_client_url(@client)
    assert_select "option", text: "For an organisation (御中)"

    get business_profile_url
    assert_select "h1", text: "Business profile"
    assert_select "dt", text: "Trade name (屋号)"
    assert_select "dd", text: "山田デザイン事務所"
    assert_select "dt", text: "Registration date (登録日)"
    assert_equal [ "Business", "Qualified invoice (インボイス) registration", "Addresses", "Bank accounts for payment", "Cash" ], css_select("main h2").map(&:text)

    book.bank_accounts.create!(bank_name: "みずほ銀行", number: "7654321")
    get business_profile_url
    assert_select "#bank-accounts li", text: /みずほ銀行 Ordinary \(普通\) 7654321/
    assert_select "#bank-accounts li", text: /Default/
    get new_bank_account_url
    assert_select "h1", text: "Add a bank account"
    post business_addresses_url, params: { business_address: { label: "Home" } }
    assert_select "p.text-negative", text: "Please enter an address"

    delete client_url(@client)
    assert_equal "“株式会社テックコープ” can't be deleted, because there are invoices or receipts addressed to them.", flash[:alert]
  end

  test "the PDF an English reader opens is the same Japanese document" do
    get pdf_document_url(@document)
    assert_equal "application/pdf", response.media_type
    english_reader = text_of(response.body)

    user.update!(locale: "ja")
    get pdf_document_url(@document)

    assert_equal text_of(response.body), english_reader
    [ "請　求　書", "INV-2099-001", "株式会社テックコープ 御中", "登録番号 T1234567890123", "源泉徴収税額" ].each do |expected|
      assert_includes english_reader, expected
    end
    assert_no_match(/Invoice|Draft|Total|withh/i, english_reader)
  end

  private

  # Each piece of text as it was drawn, one per line (as in DocumentPdfTest).
  def text_of(data)
    PDF::Reader.new(StringIO.new(data)).pages.flat_map do |page|
      PDF::Reader::PageTextReceiver.new.tap { |receiver| page.walk(receiver) }.runs.map(&:text)
    end.join("\n")
  end
end
