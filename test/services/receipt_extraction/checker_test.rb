# frozen_string_literal: true

require "test_helper"
require "support/receipt_extraction_helper"

class ReceiptExtraction::CheckerTest < ActiveSupport::TestCase
  include ReceiptExtractionHelper

  TODAY = Date.new(2026, 12, 13)
  MIXED = [ { "rate" => "10", "amount" => 1100, "tax" => 100 }, { "rate" => "8", "amount" => 2160, "tax" => 160 } ].freeze

  # [ what, overrides to a clean receipt, field, expected status, (part of the reason) ]
  CASES = [
    # date
    [ "a 西暦 date that matches", {}, "date", "ok" ],
    [ "a 和暦 date that matches", { date_text: "令和8年12月3日" }, "date", "ok" ],
    [ "an abbreviated 和暦 date", { date_text: "R8.12.3" }, "date", "ok" ],
    [ "a two-digit year read as 西暦", { date_text: "26/12/03" }, "date", "ok" ],
    [ "a two-digit year read as 令和", { date_text: "08/12/03" }, "date", "ok" ],
    [ "a 和暦 date parsed into the wrong year", { date_text: "令和7年12月3日" }, "date", "suspect", "2025-12-03" ],
    [ "a day that differs from the print", { date_text: "2026年12月8日" }, "date", "suspect", "2026-12-08" ],
    [ "a printed date with no year", { date_text: "12/03" }, "date", "suspect", "解釈できません" ],
    [ "a date with no printed text", { date_text: nil }, "date", "suspect", "照合できません" ],
    [ "a date in the future", { date_text: "2026年12月14日", date: "2026-12-14" }, "date", "suspect", "未来" ],
    [ "today's date", { date_text: "2026年12月13日", date: "2026-12-13" }, "date", "ok" ],
    [ "a date over three years old", { date_text: "2023年12月12日", date: "2023-12-12" }, "date", "suspect", "3年以上前" ],
    [ "a date exactly three years old", { date_text: "2023年12月13日", date: "2023-12-13" }, "date", "ok" ],
    [ "a value that isn't a date", { date: "2026-02-30" }, "date", "suspect", "日付として読めません" ],
    [ "no date", { date: nil, date_text: nil }, "date", "missing" ],

    # 登録番号
    [ "a registration number", {}, "registration_number", "ok" ],
    [ "a full-width registration number", { registration_number: "Ｔ１２３４５６７８９０１２３" }, "registration_number", "ok" ],
    [ "a registration number printed with hyphens", { registration_number: "T1-2345-6789-0123" }, "registration_number", "ok" ],
    [ "twelve digits", { registration_number: "T123456789012" }, "registration_number", "suspect", "13桁" ],
    [ "fourteen digits", { registration_number: "T12345678901234" }, "registration_number", "suspect" ],
    [ "no T", { registration_number: "1234567890123" }, "registration_number", "suspect" ],
    [ "a letter among the digits", { registration_number: "T12345678901O3" }, "registration_number", "suspect" ],
    [ "a phone number", { registration_number: "03-1234-5678" }, "registration_number", "suspect" ],
    [ "no registration number", { registration_number: nil }, "registration_number", "missing" ],

    # total
    [ "a total that matches its print", {}, "total", "ok" ],
    [ "a total printed with 円 and full-width digits", { total_text: "３，５２０円" }, "total", "ok" ],
    [ "a total printed with the tax beside it", { total_text: "¥3,520 (内消費税 ¥320)" }, "total", "ok" ],
    [ "a total that differs from its print", { total: 3250 }, "total", "suspect", "3520" ],
    [ "a total with no printed text", { total_text: nil }, "total", "suspect", "照合できません" ],
    [ "a zero total", { total: 0, total_text: "¥0" }, "total", "suspect", "正の整数" ],
    [ "a negative total", { total: -3520 }, "total", "suspect", "正の整数" ],
    [ "a fractional total", { total: 3520.5 }, "total", "suspect", "正の整数" ],
    [ "no total", { total: nil, total_text: nil }, "total", "missing" ],

    # 税率ごとの内訳
    [ "a single rate that adds up", {}, "tax_lines", "ok" ],
    [ "tax rounded up by the shop", { tax_lines: [ { "rate" => "10", "amount" => 3520, "tax" => 321 } ] }, "tax_lines", "ok" ],
    [ "tax two yen off", { tax_lines: [ { "rate" => "10", "amount" => 3520, "tax" => 322 } ] }, "tax_lines", "ok" ],
    [ "tax three yen off", { tax_lines: [ { "rate" => "10", "amount" => 3520, "tax" => 323 } ] }, "tax_lines", "suspect", "合いません" ],
    [ "a mixed-rate receipt that adds up", { total: 3260, total_text: "¥3,260", tax_lines: MIXED }, "tax_lines", "ok" ],
    [ "a mixed-rate receipt that doesn't add up", { tax_lines: MIXED }, "tax_lines", "suspect", "内訳の合計 ¥3260 が合計 ¥3520 と一致しません" ],
    [ "8% tax worked out at 10%", { total: 2160, total_text: "¥2,160", tax_lines: [ { "rate" => "8", "amount" => 2160, "tax" => 196 } ] },
      "tax_lines", "suspect", "8%の消費税" ],
    [ "a tax-exclusive amount", { tax_lines: [ { "rate" => "10", "amount" => 3200, "tax" => 320 } ] }, "tax_lines", "suspect", "税抜の可能性" ],
    [ "an untaxed line with the rest", { tax_lines: [ { "rate" => "10", "amount" => 3320, "tax" => 301 }, { "rate" => "none", "amount" => 200, "tax" => nil } ] },
      "tax_lines", "ok" ],
    [ "tax on an untaxed line", { tax_lines: [ { "rate" => "none", "amount" => 3520, "tax" => 320 } ] }, "tax_lines", "suspect", "対象外なのに" ],
    [ "the same rate twice", { tax_lines: [ { "rate" => "10", "amount" => 1760, "tax" => 160 } ] * 2 }, "tax_lines", "suspect", "同じ税率" ],
    [ "an amount the model left empty", { tax_lines: [ { "rate" => "10", "amount" => nil, "tax" => 320 } ] }, "tax_lines", "suspect", "読み取れていません" ],
    [ "a rate with no tax printed", { tax_lines: [ { "rate" => "10", "amount" => 3520, "tax" => nil } ] }, "tax_lines", "ok" ],
    [ "no breakdown", { tax_lines: [] }, "tax_lines", "missing" ],

    # plain presence
    [ "no vendor", { vendor_name: nil }, "vendor_name", "missing" ],
    [ "a blank vendor", { vendor_name: "  " }, "vendor_name", "missing" ],
    [ "no payment method", { payment_method: nil }, "payment_method", "missing" ],
    [ "no description", { description: nil }, "description", "missing" ]
  ].freeze

  CASES.each do |what, overrides, field, status, reason|
    test "#{field}: #{what} is #{status}" do
      check = ReceiptExtraction::Checker.call(receipt(**overrides), today: TODAY)[field]

      assert_equal status, check["status"], check["reason"]
      assert_includes check["reason"], reason if reason
      assert_nil check["reason"] if status == "ok"
    end
  end

  test "a clean receipt is ok in every field" do
    checks = ReceiptExtraction::Checker.call(receipt, today: TODAY)

    assert_equal ReceiptExtraction::Checker::FIELDS, checks.keys
    assert_equal [ "ok" ], checks.values.map { |check| check["status"] }.uniq
  end

  test "one bad field leaves the others ok" do
    checks = ReceiptExtraction::Checker.call(receipt(registration_number: "T123"), today: TODAY)

    assert_equal [ "registration_number" ], checks.reject { |_, check| check["status"] == "ok" }.keys
  end

  test "an expense with the same date and amount is a possible duplicate" do
    year = book.fiscal_years.create!(year: 2026)
    expense = year.expenses.create!(date: Date.new(2026, 12, 3), amount: 3520, description: "文房具")
    year.expenses.create!(date: Date.new(2026, 12, 3), amount: 999, description: "別の買い物")

    check = ReceiptExtraction::Checker.call(receipt, book: book, today: TODAY)["duplicate"]
    assert_equal "suspect", check["status"]
    assert_includes check["reason"], "Expense ##{expense.id}"

    assert_equal "ok", ReceiptExtraction::Checker.call(receipt(total: 3521, total_text: "¥3,521"), book: book, today: TODAY)["duplicate"]["status"]
    assert_equal "ok", ReceiptExtraction::Checker.call(receipt, book: book, today: TODAY, duplicates: false)["duplicate"]["status"]
  end

  test "another book's expense with the same date and amount is nobody's duplicate" do
    create_book.fiscal_years.create!(year: 2026).expenses.create!(date: Date.new(2026, 12, 3), amount: 3520, description: "他人の文房具")

    assert_equal "ok", ReceiptExtraction::Checker.call(receipt, book: book, today: TODAY)["duplicate"]["status"]
    assert_equal "ok", ReceiptExtraction::Checker.call(receipt, today: TODAY)["duplicate"]["status"] # no book, nothing to compare with
  end
end
