# frozen_string_literal: true

require "test_helper"
require "pdf/reader"

# documents#preview: the form's params in, the PDF out, nothing written.
class DocumentPreviewTest < ActionDispatch::IntegrationTest
  setup { sign_in }

  WRITES = [ "Document.count", "DocumentLine.count", "ActiveStorage::Blob.count", "ActiveStorage::Attachment.count" ].freeze

  setup do
    book.create_business_profile!(trade_name: "山田デザイン事務所", registration_number: "T1234567890123")
    @client = book.clients.create!(name: "株式会社テックコープ")
  end

  test "valid form params come back as the draft PDF, and nothing is written" do
    assert_no_difference WRITES do
      post preview_documents_url, params: { document: form_params }
    end

    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert response.body.start_with?("%PDF-")
    text = text_of(response.body)
    # 160 × 5,000 = 800,000, + 10%
    [ "請　求　書", "INV-2099-001", "株式会社テックコープ 御中", "登録番号 T1234567890123", "開発 7月分", "160", "時間", "¥880,000" ].each do |expected|
      assert_includes text, expected
    end
    assert_includes text.lines(chomp: true), "書" # the 下書き watermark
  end

  test "a blank number shows the one it would get, without taking it" do
    post preview_documents_url, params: { document: form_params(number: "") }
    assert_includes text_of(response.body), "INV-2099-001"

    post preview_documents_url, params: { document: form_params(number: "", kind: "receipt") }
    assert_includes text_of(response.body), "REC-2099-001"
    assert_not Document.exists?
  end

  test "the edit form's params preview without touching the saved draft" do
    document = book.documents.new(client: @client, issued_on: Date.new(2099, 6, 30), subject: "保存済み")
    document.lines.build(description: "保存済みの行", unit_price: 1_000)
    document.lines.build(description: "消す行", unit_price: 2_000)
    document.save!
    kept, removed = document.lines.to_a

    assert_no_difference WRITES do
      post preview_documents_url, params: { _method: "post", document: form_params(number: document.number, subject: "書きかけ", lines_attributes: {
        "0" => { id: kept.id, description: "書きかけの行", quantity: "2", unit_price: "1500", tax_rate: "standard" },
        "1" => { id: removed.id, description: "消す行", quantity: "1", unit_price: "2000", tax_rate: "standard", _destroy: "1" },
        "2" => { description: "", quantity: "1", unit_price: "", tax_rate: "standard" } # the blank row
      }) }
    end

    text = text_of(response.body)
    assert_includes text, "書きかけの行"
    assert_includes text, "¥3,300" # 2 × 1,500 + 10%
    assert_not_includes text, "消す行"
    assert_equal [ "保存済み", [ "保存済みの行", "消す行" ] ], [ document.reload.subject, document.lines.map(&:description) ]
  end

  test "while the form can't make a document yet, a hint says what's missing" do
    {
      form_params(client_id: "") => "取引先を選ぶと",
      form_params(client_id: "0") => "取引先を選ぶと",
      form_params(issued_on: "") => "発行日を入力すると",
      form_params(lines_attributes: {}) => "明細の数量と単価を入力すると",
      form_params(lines_attributes: { "0" => { description: "開発", quantity: "1", unit_price: "", tax_rate: "standard" } }) => "明細の数量と単価を入力すると",
      form_params(lines_attributes: { "0" => { description: "開発", quantity: "1", unit_price: "100", tax_rate: "25%" } }) => "入力内容を確かめてください",
      form_params(kind: "estimate") => "入力内容を確かめてください"
    }.each do |params, hint|
      assert_no_difference(WRITES) { post preview_documents_url, params: { document: params } }
      assert_response :unprocessable_entity
      assert_equal "text/plain", response.media_type
      assert_match hint, response.body
    end

    BusinessProfile.delete_all
    post preview_documents_url, params: { document: form_params }
    assert_response :unprocessable_entity
    assert_match "事業者情報を登録すると", response.body
  end

  test "half-typed values don't break the preview" do
    post preview_documents_url, params: { document: form_params(due_on: "2099-13-45", transacted_on: "x", lines_attributes: {
      "0" => { description: "", quantity: "0.5", unit_price: "-300", tax_rate: "exempt" },
      "1" => { description: "開発", quantity: "1e3", unit_price: "100", tax_rate: "standard" }
    }) }

    assert_response :success
    assert response.body.start_with?("%PDF-")
  end

  test "the form page is wide, with a preview pane that stays hidden until JavaScript shows it" do
    get new_document_url

    assert_select "main div[class~='max-w-[100rem]']"
    assert_select "div[data-controller=document-form][data-document-form-preview-url-value='#{preview_documents_path}']" do
      assert_select "form[data-document-form-target=form]"
      assert_select "aside[hidden][data-document-form-target=preview] iframe", count: 2
    end

    get documents_url
    assert_select "main div[class~='max-w-5xl']"
  end

  test "the demo previews too" do
    Rails.configuration.x.demo = true
    post preview_documents_url, params: { document: form_params }
    assert_response :success
    assert_equal 0, ActiveStorage::Blob.count
  ensure
    Rails.configuration.x.demo = false
  end

  private

  def form_params(**overrides)
    { kind: "invoice", client_id: @client.id, number: "INV-2099-001", issued_on: "2099-07-31", due_on: "2099-08-31",
      subject: "開発業務委託 (7月分)", tax_inclusive: "0", withholding: "0", notes: "",
      lines_attributes: { "0" => { description: "開発 7月分", quantity: "160", unit: "時間", unit_price: "5000", tax_rate: "standard" } } }.merge(overrides)
  end

  def text_of(data)
    PDF::Reader.new(StringIO.new(data)).pages.flat_map do |page|
      PDF::Reader::PageTextReceiver.new.tap { |receiver| page.walk(receiver) }.runs.map(&:text)
    end.join("\n")
  end
end
