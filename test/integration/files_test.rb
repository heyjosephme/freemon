# frozen_string_literal: true

require "test_helper"
require "support/book_world"

# Uploaded receipts, invoices, document PDFs and scan originals are reachable
# only by a signed-in user who owns the book they belong to. (IsolationTest
# walks these routes as well; this is the detail.)
class FilesTest < ActionDispatch::IntegrationTest
  setup do
    @mine = BookWorld.new(self, marker: "自分")
    @theirs = BookWorld.new(self, marker: "他人")
    @receipt = @mine.expense.receipts.first
    @path = fiscal_year_expense_receipt_path(@mine.fiscal_year, @mine.expense, @receipt)
  end

  test "the owner opens a receipt and an invoice, which browsers and proxies are told not to keep" do
    sign_in @mine.user

    get @path
    assert_response :success
    assert_equal BookWorld::PDF, response.body
    assert_equal "application/pdf", response.media_type
    assert_match(/\Ainline; filename=/, response.headers["Content-Disposition"])
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]

    get fiscal_year_revenue_invoice_path(@mine.fiscal_year, @mine.revenue, @mine.revenue.invoices.first)
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "the edit forms link each file to the app's own route for it" do
    sign_in @mine.user

    get edit_fiscal_year_expense_path(@mine.fiscal_year, @mine.expense)
    assert_select "a[href='#{@path}']", text: "自分-receipt.pdf"

    get edit_fiscal_year_revenue_path(@mine.fiscal_year, @mine.revenue)
    assert_select "a[href='#{fiscal_year_revenue_invoice_path(@mine.fiscal_year, @mine.revenue, @mine.revenue.invoices.first)}']"
    assert_no_match(%r{rails/active_storage}, response.body)
  end

  test "a link copied to someone else doesn't work: signed out it asks for a sign-in, signed in as another person it is a 404" do
    get @path
    assert_redirected_to new_session_url

    sign_in @theirs.user
    get @path
    assert_response :not_found
    assert_not_equal "application/pdf", response.media_type
    assert_not_includes response.body, BookWorld::PDF
  end

  test "a file is only served under the record it is attached to" do
    sign_in @mine.user
    other = @mine.fiscal_year.expenses.create!(description: "別の経費", amount: 500, date: Date.new(2099, 2, 1))

    get fiscal_year_expense_receipt_path(@mine.fiscal_year, other, @receipt)
    assert_response :not_found

    # An invoice's id isn't a receipt's, and the other way round.
    get fiscal_year_expense_receipt_path(@mine.fiscal_year, @mine.expense, @mine.revenue.invoices.first)
    assert_response :not_found
    get fiscal_year_revenue_invoice_path(@mine.fiscal_year, @mine.revenue, @receipt)
    assert_response :not_found
  end

  test "an issued document's PDF is the owner's alone, and isn't kept either" do
    sign_in @mine.user
    get pdf_document_path(@mine.issued_document)
    assert_response :success
    assert_equal [ "application/pdf", "no-store" ], [ response.media_type, response.headers["Cache-Control"] ]

    sign_in @theirs.user
    get pdf_document_path(@mine.issued_document)
    assert_response :not_found
  end

  test "Active Storage's own URLs don't exist: not for a blob, the disk service or direct uploads" do
    routes = Rails.application.routes.routes.map { |route| route.path.spec.to_s }
    assert_empty routes.grep(/active_storage|action_mailbox|conductor/)

    sign_in @mine.user
    blob = @receipt.blob
    [ "/rails/active_storage/blobs/redirect/#{blob.signed_id}/receipt.pdf",
      "/rails/active_storage/blobs/proxy/#{blob.signed_id}/receipt.pdf",
      "/rails/active_storage/blobs/#{blob.signed_id}/receipt.pdf",
      "/rails/active_storage/disk/#{ActiveStorage.verifier.generate({ key: blob.key }, purpose: :blob_key)}/receipt.pdf" ].each do |url|
      get url
      assert_response :not_found, url
    end

    assert_no_difference -> { ActiveStorage::Blob.count } do
      post "/rails/active_storage/direct_uploads", params: { blob: { filename: "x.pdf", byte_size: 1, checksum: "x", content_type: "application/pdf" } }
    end
    assert_response :not_found
  end

  test "a scan's original has no URL at all until the review screen serves it" do
    assert @mine.receipt_scan.original.attached?
    assert_empty Rails.application.routes.routes.map { |route| route.path.spec.to_s }.grep(/scan/)
  end

  test "a file that a browser could run is sent as a download with a harmless type" do
    sign_in @mine.user
    @mine.expense.receipts.attach(io: StringIO.new("<script>alert(document.cookie)</script>"), filename: "receipt.html", content_type: "text/html")
    @mine.expense.receipts.attach(io: StringIO.new("<svg xmlns='http://www.w3.org/2000/svg' onload='alert(1)'/>"), filename: "receipt.svg", content_type: "image/svg+xml")

    @mine.expense.receipts.last(2).each do |file|
      get fiscal_year_expense_receipt_path(@mine.fiscal_year, @mine.expense, file)

      assert_response :success
      assert_equal "application/octet-stream", response.media_type, file.filename.to_s
      assert_match(/\Aattachment; filename=/, response.headers["Content-Disposition"])
    end
  end

  # --- the signed ids a form sends back to keep its files

  test "saving a form keeps the record's own files and adds the new upload" do
    sign_in @mine.user

    patch fiscal_year_expense_path(@mine.fiscal_year, @mine.expense), params: { expense: {
      description: "自分の文房具", receipts: [ "", @receipt.signed_id, file_fixture_upload("document.pdf", "application/pdf") ]
    } }

    assert_equal [ "document.pdf", "自分-receipt.pdf" ], @mine.expense.reload.receipts.map { |file| file.filename.to_s }.sort
  end

  test "somebody else's file can't be attached by sending its signed id" do
    sign_in @mine.user
    leaked = @theirs.expense.receipts.first.signed_id

    patch fiscal_year_expense_path(@mine.fiscal_year, @mine.expense), params: { expense: { receipts: [ @receipt.signed_id, leaked ] } }
    assert_equal [ @receipt.blob ], @mine.expense.reload.receipts.map(&:blob)

    patch fiscal_year_revenue_path(@mine.fiscal_year, @mine.revenue), params: { revenue: {
      invoices: [ @mine.revenue.invoices.first.signed_id, @theirs.revenue.invoices.first.signed_id ]
    } }
    assert_equal [ "自分-invoice.pdf" ], @mine.revenue.reload.invoices.map { |file| file.filename.to_s }

    # Their records still have their files.
    assert_equal [ 1, 1 ], [ @theirs.expense.reload.receipts.count, @theirs.revenue.reload.invoices.count ]
  end

  test "a new record takes uploads only: no signed id, not even of one's own file elsewhere" do
    sign_in @mine.user

    assert_difference -> { @mine.fiscal_year.expenses.count }, 1 do
      post fiscal_year_expenses_path(@mine.fiscal_year), params: { expense: {
        description: "新しい経費", amount: 800, date: "2099-07-01", receipts: [ @receipt.signed_id, @theirs.expense.receipts.first.signed_id ]
      } }
    end

    assert_empty @mine.fiscal_year.expenses.find_by!(description: "新しい経費").receipts
    assert_equal 1, @mine.expense.reload.receipts.count # still where it was
  end

  test "a made-up signed id is ignored" do
    sign_in @mine.user

    patch fiscal_year_expense_path(@mine.fiscal_year, @mine.expense), params: { expense: { receipts: [ @receipt.signed_id, "not-a-signed-id" ] } }

    assert_response :redirect
    assert_equal [ @receipt.blob ], @mine.expense.reload.receipts.map(&:blob)
  end
end
