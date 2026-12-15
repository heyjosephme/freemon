# frozen_string_literal: true

require "test_helper"

class DocumentsIntegrationTest < ActionDispatch::IntegrationTest
  setup { sign_in }

  setup do
    book.create_business_profile!(trade_name: "山田デザイン事務所", registration_number: "T1234567890123")
    @client = book.clients.create!(name: "株式会社テックコープ")
    @document = book.documents.new(client: @client, issued_on: Date.new(2099, 6, 30))
    @document.lines.build(description: "制作費", unit_price: 100_000)
    @document.save!
  end

  teardown do
    Rails.configuration.x.demo = false
  end

  test "an issued document can't be updated or deleted" do
    @document.issue!

    patch document_url(@document), params: { document: { subject: "書き換え" } }
    assert_redirected_to document_url(@document)
    assert_equal "発行済みの書類は変更できません。", flash[:alert]

    delete document_url(@document)
    assert_equal "発行済みの書類は変更できません。", flash[:alert]
    assert_nil @document.reload.subject
  end

  test "a draft can be deleted, and issuing twice does nothing more" do
    post issue_document_url(@document)
    assert_equal "請求書を発行しました。", flash[:notice]
    post issue_document_url(@document)
    assert_equal "すでに発行されています。", flash[:alert]

    draft = book.documents.new(client: @client, issued_on: Date.new(2099, 7, 1)).tap { |d| d.lines.build(description: "A", unit_price: 1) }
    draft.save!
    assert_difference("Document.count", -1) { delete document_url(draft) }
  end

  test "issuing asks for the business profile first" do
    BusinessProfile.delete_all

    post issue_document_url(@document)

    assert_redirected_to business_profile_url
    assert @document.reload.draft?
  end

  test "registering revenue without that fiscal year says so and creates nothing" do
    @document.issue!

    post register_revenue_document_url(@document)

    assert_redirected_to document_url(@document)
    assert_equal "2099年の年度がまだありません。年度を追加してから登録してください。", flash[:alert]
    assert_not FiscalYear.exists?(year: 2099)
    assert_not Revenue.exists?
  end

  test "registering twice keeps one revenue, and deleting it brings the button back" do
    fiscal_year = book.fiscal_years.create!(year: 2099)
    @document.issue!

    post register_revenue_document_url(@document)
    post register_revenue_document_url(@document)
    assert_match "登録できません", flash[:alert]
    revenue = fiscal_year.revenues.sole

    get document_url(@document)
    assert_select "#document-actions form[action='#{register_revenue_document_path(@document)}']", count: 0
    assert_select "#document-actions a[href='#{edit_fiscal_year_revenue_path(fiscal_year, revenue)}']"

    # Voiding waits until the sale is gone.
    post void_document_url(@document)
    assert_match "先にその売上を削除してください", flash[:alert]
    assert @document.reload.issued?

    delete fiscal_year_revenue_url(fiscal_year, revenue)
    get document_url(@document)
    assert_select "#document-actions form[action='#{register_revenue_document_path(@document)}']"

    post void_document_url(@document)
    assert @document.reload.void?
    get document_url(@document)
    assert_select "#document-actions form", count: 0
  end

  test "drafts and voided documents never reach the books" do
    book.fiscal_years.create!(year: 2099)

    post register_revenue_document_url(@document)
    assert_not Revenue.exists?

    @document.issue!
    @document.void!
    post register_revenue_document_url(@document)
    assert_not Revenue.exists?
  end

  test "a draft's PDF is a preview rendered on request; an issued one is the stored copy" do
    get pdf_document_url(@document)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert response.body.start_with?("%PDF-")
    assert_not @document.pdf.attached?

    @document.issue!
    @client.update!(name: "改名株式会社") # the stored copy doesn't follow later edits
    get pdf_document_url(@document)
    assert_equal @document.pdf.download, response.body
    assert_match "INV-2099-001.pdf", response.headers["Content-Disposition"]
  end

  test "the form starts on the default address and bank account, and saves the ones picked" do
    get new_document_url(kind: :invoice)
    assert_select "select[name='document[business_address_id]'], select[name='document[bank_account_id]']", count: 0
    assert_select "a[href='#{business_profile_path}']", text: "事業者情報で追加", count: 2 # nothing to choose yet, so where to add

    home = book.business_addresses.create!(label: "自宅", address: "東京都渋谷区1-2-3")
    office = book.business_addresses.create!(label: "事務所", address: "東京都港区4-5-6")
    main = book.bank_accounts.create!(bank_name: "みずほ銀行", number: "7654321")
    net = book.bank_accounts.create!(label: "ネット", bank_name: "ネット銀行", number: "1111111")

    get new_document_url(kind: :invoice)
    assert_select "select[name='document[business_address_id]'] option[selected]", text: "自宅"
    assert_select "select[name='document[bank_account_id]'] option[selected]", text: "みずほ銀行 普通 7654321"
    assert_select "select[name='document[bank_account_id]'] option", count: 2
    get new_document_url(kind: :receipt)
    assert_select "select[name='document[business_address_id]']"
    assert_select "select[name='document[bank_account_id]']", count: 0 # a 領収書 prints no 振込先

    post documents_url, params: { document: { client_id: @client.id, issued_on: "2099-07-31", business_address_id: office.id, bank_account_id: net.id,
                                              lines_attributes: { "0" => { description: "制作費", quantity: 1, unit_price: 50_000 } } } }
    draft = book.documents.order(:id).last
    assert_equal [ office, net ], [ draft.business_address, draft.bank_account ]

    get edit_document_url(draft)
    assert_select "select[name='document[business_address_id]'] option[selected]", text: "事務所"
    assert_select "select[name='document[bank_account_id]'] option[selected]", text: "ネット"

    # The draft from before the settings had any follows the defaults, on its page and its form.
    get document_url(@document)
    assert_select "dd", text: "東京都渋谷区1-2-3"
    assert_select "dd", text: "みずほ銀行　普通　7654321"
    get document_url(draft)
    assert_select "dd", text: "東京都港区4-5-6"
    assert_select "dd", text: "ネット銀行　普通　1111111"

    # Once issued, its page says what it was issued with, whatever the settings become.
    post issue_document_url(draft)
    office.update!(address: "大阪府大阪市7-8-9")
    net.destroy!
    home.destroy!
    get document_url(draft)
    assert_select "dd", text: "東京都港区4-5-6"
    assert_select "dd", text: "ネット銀行　普通　1111111"
    get new_document_url(copy_from: draft.id) # 複製 starts on today's defaults
    assert_select "select[name='document[business_address_id]'] option[selected]", text: "事務所"
    assert_select "select[name='document[bank_account_id]'] option[selected]", text: "みずほ銀行 普通 7654321"
  end

  test "the list and the sidebar reach documents, clients and the profile" do
    get documents_url

    assert_select "td a[href='#{document_path(@document)}']", text: "INV-2099-001"
    assert_select "nav a[href='#{documents_path}'][aria-current=page]", text: /請求書・領収書/
    assert_select "nav a[href='#{clients_path}']", text: /取引先/
    assert_select "nav a[href='#{business_profile_path}']", text: /事業者情報/

    get clients_url
    assert_select "td", text: "株式会社テックコープ 御中"
  end

  test "the demo stores no PDF: issuing still locks, and the PDF is rendered on request" do
    Rails.configuration.x.demo = true
    fiscal_year = book.fiscal_years.create!(year: 2099)

    post issue_document_url(@document)
    assert @document.reload.issued?
    assert_not @document.pdf.attached?

    get pdf_document_url(@document)
    assert response.body.start_with?("%PDF-")

    post register_revenue_document_url(@document)
    assert_equal 110_000, fiscal_year.revenues.sole.amount
    assert_equal 0, ActiveStorage::Blob.count
  end

  test "a new invoice for a client with 支払条件 opens with the due date filled in; a receipt has none" do
    @client.update!(payment_terms: :end_of_next_month)

    travel_to Date.new(2099, 6, 10) do
      get new_document_url(kind: :invoice, client_id: @client.id)
      assert_select "select[name='document[client_id]'] option[selected][value='#{@client.id}'][data-payment-terms=end_of_next_month]"
      assert_select "input[name='document[due_on]'][value='2099-07-31']"

      get new_document_url(kind: :invoice)
      assert_select "input[name='document[due_on]']:not([value])"

      get new_document_url(kind: :receipt, client_id: @client.id)
      assert_select "input[name='document[due_on]']", count: 0
    end

    get clients_url
    assert_select "a[href='#{new_document_path(kind: :invoice, client_id: @client.id)}']", text: "請求書を作成"
    assert_select "td", text: "翌月末"
  end

  test "a line's unit is saved from the form and shown beside its quantity" do
    post documents_url, params: { document: { kind: "invoice", client_id: @client.id, issued_on: "2099-07-31", lines_attributes: {
      "0" => { description: "開発", quantity: "160", unit: " 時間 ", unit_price: "5000", tax_rate: "standard" }
    } } }

    document = Document.order(:id).last
    assert_equal "時間", document.lines.sole.unit
    get document_url(document)
    assert_select "td", text: "160 時間"
    get edit_document_url(document)
    assert_select "input[name='document[lines_attributes][0][unit]'][value='時間'][list=unit-suggestions]"
    assert_select "datalist#unit-suggestions option", count: 4
  end

  test "複製 opens a filled-in form and saves nothing; submitting it makes an independent draft" do
    @document.update!(subject: "開発業務委託 (6月分)", due_on: Date.new(2099, 7, 31), notes: "備考です")
    @document.lines.first.update!(description: "開発 6月分", quantity: 160, unit: "時間", unit_price: 5_000)
    @document.issue!

    get document_url(@document)
    assert_select "#document-actions a[href='#{new_document_path(copy_from: @document.id)}']", text: "複製"
    get documents_url
    assert_select "td a[href='#{new_document_path(copy_from: @document.id)}']", text: "複製"

    assert_no_difference [ "Document.count", "DocumentLine.count", "ActiveStorage::Blob.count" ] do
      get new_document_url(copy_from: @document.id)
    end
    assert_select "h1", text: "請求書の作成"
    assert_select "#copy-note", text: /INV-2099-001 の複製です/
    assert_select "input[name='document[number]'][value='INV-2099-002']"
    assert_select "input[name='document[issued_on]'][value='2099-07-31']" # 6/30 is month-end, so 7/31
    assert_select "input[name='document[due_on]'][value='2099-08-31']"
    assert_select "input[name='document[subject]'][value='開発業務委託 (7月分)']"
    assert_select "select[name='document[client_id]'] option[selected][value='#{@client.id}']"
    assert_select "textarea[name='document[notes]']", text: "備考です"
    assert_select "input[name='document[lines_attributes][0][description]'][value='開発 7月分']"
    assert_select "input[name='document[lines_attributes][0][quantity]'][value='160'][autofocus]"
    assert_select "input[name='document[lines_attributes][0][unit]'][value='時間']"
    assert_select "input[name='document[lines_attributes][0][id]']", count: 0

    post documents_url, params: { document: { kind: "invoice", client_id: @client.id, number: "INV-2099-002", issued_on: "2099-07-31",
      subject: "開発業務委託 (7月分)", lines_attributes: { "0" => { description: "開発 7月分", quantity: "152", unit: "時間", unit_price: "5000", tax_rate: "standard" } } } }

    copy = Document.find_by!(number: "INV-2099-002")
    assert copy.draft?
    assert_equal 836_000, copy.totals.total # 152 × 5,000 + 10%
    assert_equal [ "開発業務委託 (6月分)", "issued", 160 ], [ @document.reload.subject, @document.status, @document.lines.sole.quantity ]
  end

  test "drafts and voided documents can be copied too, and an ordinary new form has no autofocus on quantity" do
    get new_document_url(copy_from: @document.id)
    assert_select "input[name='document[number]'][value='INV-2099-002']"

    @document.issue!
    @document.void!
    get new_document_url(copy_from: @document.id)
    assert_select "input[name='document[lines_attributes][0][description]'][value='制作費']"

    get new_document_url
    assert_select "input[autofocus]", count: 0
  end
end
