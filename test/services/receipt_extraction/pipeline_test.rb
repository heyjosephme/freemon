# frozen_string_literal: true

require "test_helper"
require "support/receipt_extraction_helper"

class ReceiptExtraction::PipelineTest < ActiveSupport::TestCase
  include ReceiptExtractionHelper

  TODAY = Date.new(2026, 12, 13)

  setup { @jpeg = file_fixture("receipts/receipt.jpg").binread }

  test "a clean receipt: one item, every field ok, and the call's details kept" do
    provider = FakeProvider.new(response(input_tokens: 3100, output_tokens: 420))
    scan = run_pipeline(provider)

    assert scan.extracted?
    assert_equal "receipt", scan.image_type
    assert_equal [ "fake", "fake-model", "medium", ReceiptExtraction::Schema::PROMPT_VERSION ],
                 [ scan.provider, scan.model, scan.effort, scan.prompt_version ]
    assert_equal [ 3100, 420, "end_turn" ], [ scan.input_tokens, scan.output_tokens, scan.stop_reason ]
    assert_kind_of Integer, scan.duration_ms
    assert_equal "msg_test", scan.raw_response["id"]
    assert_equal [ "receipt.jpg", "image/jpeg", @jpeg.bytesize, Digest::SHA256.hexdigest(@jpeg) ],
                 [ scan.original_filename, scan.content_type, scan.byte_size, scan.sha256 ]

    item = scan.items.sole
    assert_equal receipt, item.extracted
    assert_empty item.flagged_fields
    assert_equal 0, item.position
  end

  test "the model gets the normalised file, the prompt and the schema" do
    provider = FakeProvider.new(response)
    run_pipeline(provider, bytes: file_fixture("receipts/receipt.heic").binread, filename: "IMG_0001.HEIC")

    input = provider.inputs.sole
    assert_equal [ :image, "image/jpeg", "IMG_0001.HEIC" ], [ input.kind, input.media_type, input.filename ]
  end

  test "a receipt with null fields: those are missing, the rest still ok" do
    unread = receipt(date: nil, date_text: nil, registration_number: nil, total: nil, total_text: nil, tax_lines: [])
    scan = run_pipeline(FakeProvider.new(response(receipts: [ unread ])))

    item = scan.items.sole
    assert scan.extracted?
    assert_equal %w[date registration_number total tax_lines], item.flagged_fields
    assert_equal [ "missing" ], item.checks.values_at(*item.flagged_fields).map { |check| check["status"] }.uniq
    assert_nil item.extracted["total"] # kept exactly as returned
  end

  test "not a receipt: extracted, with nothing in it" do
    scan = run_pipeline(FakeProvider.new(response(image_type: "not_a_receipt", receipts: [])))

    assert scan.extracted?
    assert_equal "not_a_receipt", scan.image_type
    assert_empty scan.items
  end

  test "two receipts in one photo: two items, each checked on its own" do
    second = receipt(vendor_name: "タクシーB", total: 2300, total_text: "¥2,300", registration_number: "T12")
    scan = run_pipeline(FakeProvider.new(response(receipts: [ receipt, second ])))

    assert_equal [ 0, 1 ], scan.items.map(&:position)
    assert_equal [ "テスト商店", "タクシーB" ], scan.items.map { |item| item.extracted["vendor_name"] }
    assert_empty scan.items.first.flagged_fields
    assert_equal %w[registration_number tax_lines], scan.items.second.flagged_fields
  end

  test "a file stage 1 turns away is rejected without calling the model" do
    provider = FakeProvider.new
    scan = run_pipeline(provider, bytes: "日付,内容,金額\n", filename: "expenses.csv")

    assert scan.rejected?
    assert_match(/\Aunsupported_type: /, scan.failure_reason)
    assert_empty provider.inputs
    assert_nil scan.model
    assert_empty scan.items
  end

  test "a provider error is a failed scan that says why" do
    scan = run_pipeline(FakeProvider.new(ReceiptExtraction::ProviderError.new("APIに接続できません")))

    assert scan.failed?
    assert_equal "APIに接続できません", scan.failure_reason
    assert_equal "fake-model", scan.model
    assert_kind_of Integer, scan.duration_ms
  end

  test "a refusal or a cut-off answer fails rather than being trusted" do
    %w[refusal max_tokens].each do |stop_reason|
      scan = run_pipeline(FakeProvider.new(response(stop_reason: stop_reason)))

      assert scan.failed?, stop_reason
      assert_match stop_reason, scan.failure_reason
      assert_empty scan.items
      assert_equal stop_reason, scan.raw_response["stop_reason"] # still kept
    end
  end

  test "an answer that isn't the schema's shape fails" do
    [ "not json", "[]", { "image_type" => "selfie", "receipts" => [] }, { "image_type" => "receipt" } ].each do |output|
      scan = run_pipeline(FakeProvider.new(ReceiptExtraction::Response.from_message(api_message(output))))

      assert scan.failed?, output.inspect
      assert_equal "応答がスキーマに合いません", scan.failure_reason
    end
  end

  test "a possible duplicate is flagged, unless the caller turns that check off" do
    book.fiscal_years.create!(year: 2026).expenses.create!(date: Date.new(2026, 12, 3), amount: 3520, description: "文房具")

    assert_equal [ "duplicate" ], run_pipeline(FakeProvider.new(response), book: book).items.sole.flagged_fields
    assert_empty run_pipeline(FakeProvider.new(response), book: book, duplicates: false).items.sole.flagged_fields
    assert_empty run_pipeline(FakeProvider.new(response), book: create_book).items.sole.flagged_fields # not that book's expense
  end

  test "the scan belongs to the book it was made for" do
    assert_equal book, run_pipeline(FakeProvider.new(response), book: book).book
  end

  test "the pipeline saves nothing" do
    assert_no_difference [ "ReceiptScan.count", "ReceiptScanItem.count", "ActiveStorage::Blob.count" ] do
      assert run_pipeline(FakeProvider.new(response)).new_record?
    end
  end

  private

  def run_pipeline(provider, bytes: @jpeg, filename: "receipt.jpg", **options)
    ReceiptExtraction::Pipeline.new(provider: provider, today: TODAY, **options).call(bytes, filename: filename)
  end
end
