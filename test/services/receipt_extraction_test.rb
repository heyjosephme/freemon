# frozen_string_literal: true

require "test_helper"
require "support/receipt_extraction_helper"

class ReceiptExtractionTest < ActiveSupport::TestCase
  include ReceiptExtractionHelper

  KEY = ReceiptExtraction::API_KEY_ENV

  teardown do
    [ KEY, "ANTHROPIC_API_KEY", ReceiptExtraction::MODEL_ENV, ReceiptExtraction::EFFORT_ENV ].each { |name| ENV.delete(name) }
    Rails.configuration.x.demo = false
  end

  test "off unless the app's own key is set" do
    assert_not ReceiptExtraction.enabled?
    assert_raises(ReceiptExtraction::Disabled) { ReceiptExtraction.provider }

    ENV[KEY] = ""
    assert_not ReceiptExtraction.enabled?

    ENV[KEY] = "sk-test"
    assert ReceiptExtraction.enabled?
  end

  test "a key exported for other tools doesn't switch it on" do
    ENV["ANTHROPIC_API_KEY"] = "sk-someone-elses"

    assert_not ReceiptExtraction.enabled?
  end

  test "always off in the demo" do
    ENV[KEY] = "sk-test"
    Rails.configuration.x.demo = true

    assert_not ReceiptExtraction.enabled?
    assert_raises(ReceiptExtraction::Disabled) { ReceiptExtraction.provider }
  end

  test "the model and effort come from the environment" do
    ENV[KEY] = "sk-test"
    assert_equal [ "claude-opus-5-5", "medium" ], [ ReceiptExtraction.model, ReceiptExtraction.effort ]

    ENV[ReceiptExtraction::MODEL_ENV] = "claude-haiku-5-5"
    ENV[ReceiptExtraction::EFFORT_ENV] = "low"
    provider = ReceiptExtraction.provider

    assert_equal [ "anthropic", "claude-haiku-5-5", "low" ], [ provider.name, provider.model, provider.effort ]
    assert_equal "claude-sonnet-5-5", ReceiptExtraction.provider(model: "claude-sonnet-5-5").model
  end

  test "scan! keeps the original file, the raw response, the data and the checks" do
    bytes = file_fixture("receipts/receipt.heic").binread
    scan = ReceiptExtraction.scan!(bytes, filename: "IMG_0001.HEIC", book: book, provider: FakeProvider.new(response))
    scan.reload

    assert scan.extracted?
    assert_equal book, scan.book
    assert_equal bytes, scan.original.download # the untouched upload, not the JPEG that was sent
    assert_equal [ "IMG_0001.HEIC", "image/heic" ], [ scan.original.filename.to_s, scan.original.content_type ]
    assert_equal "msg_test", scan.raw_response["id"]

    item = scan.items.sole
    assert_equal 3520, item.extracted["total"]
    assert_equal "ok", item.checks.dig("total", "status")
    assert_nil item.confirmed
    assert_nil item.expense
  end

  test "scan! keeps rejected files too" do
    scan = ReceiptExtraction.scan!("not an image", filename: "notes.txt", book: book, provider: FakeProvider.new)

    assert scan.reload.rejected?
    assert scan.original.attached?
  end

  test "deleting the expense a receipt became leaves the scan" do
    scan = ReceiptExtraction.scan!(file_fixture("receipts/receipt.jpg").binread, filename: "r.jpg", book: book, provider: FakeProvider.new(response))
    expense = book.fiscal_years.create!(year: 2026).expenses.create!(date: Date.new(2026, 12, 3), amount: 3520, description: "文房具")
    scan.items.sole.update!(expense: expense)

    expense.destroy!

    assert_nil scan.items.sole.reload.expense_id
  end

  test "a scanned receipt can't become an expense in another book" do
    scan = ReceiptExtraction.scan!(file_fixture("receipts/receipt.jpg").binread, filename: "r.jpg", book: book, provider: FakeProvider.new(response))
    elsewhere = create_book.fiscal_years.create!(year: 2026).expenses.create!(date: Date.new(2026, 12, 3), amount: 3520, description: "文房具")

    item = scan.items.sole
    assert_not item.update(expense: elsewhere)
    assert_equal [ "この帳簿の経費ではありません" ], item.errors[:expense]
  end

  test "the same file can be scanned in two books" do
    bytes = file_fixture("receipts/receipt.jpg").binread
    scans = [ book, create_book ].map { |owner| ReceiptExtraction.scan!(bytes, filename: "r.jpg", book: owner, provider: FakeProvider.new(response)) }

    assert_equal 1, scans.map(&:sha256).uniq.size
    assert_equal [ [ scans.first ], [ scans.second ] ], scans.map { |scan| scan.book.receipt_scans.to_a }
  end
end
