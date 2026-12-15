# frozen_string_literal: true

require "test_helper"

class ConsumptionTaxCalculatorTest < ActiveSupport::TestCase
  # 2026: ¥1,100,000 of sales, and four ¥110,000 expenses: with an invoice, without one in June
  # and in November (either side of the 経過措置 dropping from 80% to 70% on 2026-10-01), and unset.
  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2026)
    @fiscal_year.revenues.create!(client_name: "C", amount: 1_100_000, date: Date.new(2026, 6, 1))
    [ [ true, 6 ], [ false, 6 ], [ false, 11 ], [ nil, 6 ] ].each do |invoice, month|
      @fiscal_year.expenses.create!(description: "E", amount: 110_000, category: :other, business_ratio: 100,
                                    invoice_eligible: invoice, date: Date.new(2026, month, 1))
    end
  end

  def calculate = ConsumptionTaxCalculator.new(@fiscal_year.reload).calculate

  test "本則課税 credits purchases with an invoice, and those without one at the 経過措置 share for their date" do
    result = calculate

    assert_equal 100_000, result[:output_tax]           # 1,100,000 × 10/110
    assert_equal 10_000, result[:input_tax]             # the one with an invoice
    assert_equal 20_000, result[:no_invoice_tax]
    assert_equal 15_000, result[:transitional_credit]   # 10,000 × 80% (June) + 10,000 × 70% (November)
    assert_equal 10_000, result[:unset_invoice_tax]     # not credited
    # 100,000 − 10,000 − 15,000. Before the 経過措置 was applied: 90,000.
    assert_equal 75_000, result[:methods][:standard]
  end

  test "unset, the cheapest method the year allows is used, and it says so" do
    result = calculate

    assert_equal %i[standard simplified twenty_percent], result[:methods].keys
    assert_equal 50_000, result[:methods][:simplified] # 第五種事業 assumed: 100,000 × (1 − 50%)
    assert_equal 20_000, result[:methods][:twenty_percent]
    assert result[:unset]
    assert_equal :twenty_percent, result[:method]
    assert_equal 20_000, result[:payable]
  end

  test "a chosen method is used even when another would be lower" do
    @fiscal_year.update!(consumption_tax_method: :standard)
    result = calculate

    assert_not result[:unset]
    assert_equal :standard, result[:method]
    assert_equal 75_000, result[:payable]
  end

  test "簡易課税 uses the みなし仕入率 of the year's 事業区分" do
    @fiscal_year.update!(consumption_tax_method: :simplified, simplified_business_class: 1)
    assert_equal 10_000, calculate[:payable] # 100,000 × (1 − 90%)

    @fiscal_year.update!(simplified_business_class: 6)
    assert_equal 60_000, calculate[:payable] # 100,000 × (1 − 40%)
  end

  test "a 免税事業者 pays nothing, and the year posts no 租税公課 or 未払金" do
    @fiscal_year.update!(consumption_tax_method: :exempt)

    assert_equal 0, calculate[:payable]
    assert_equal 0, @fiscal_year.consumption_tax_expense
    assert_empty @fiscal_year.journal_entries.where(source: @fiscal_year)
  end

  test "an accrued year posts its 消費税 as 租税公課 against 未払金, so the 免税 test above is no accident" do
    @fiscal_year.update!(consumption_tax_method: :standard)

    entry = @fiscal_year.journal_entries.find_by!(source: @fiscal_year)
    assert_equal [ [ "501", "debit", 75_000 ], [ "202", "credit", 75_000 ] ], entry.lines.map { |line| [ line.account.code, line.side, line.amount ] }
  end

  test "2027 offers the 3割特例 and not the 2割特例; 2029 neither" do
    assert_equal %i[exempt standard simplified twenty_percent], book.fiscal_years.new(year: 2026).consumption_tax_methods
    assert_equal %i[exempt standard simplified thirty_percent], book.fiscal_years.new(year: 2027).consumption_tax_methods
    assert_equal %i[exempt standard simplified thirty_percent], book.fiscal_years.new(year: 2028).consumption_tax_methods
    assert_equal %i[exempt standard simplified], book.fiscal_years.new(year: 2029).consumption_tax_methods

    year = book.fiscal_years.create!(year: 2027)
    year.revenues.create!(client_name: "C", amount: 1_100_000, date: Date.new(2027, 6, 1))
    assert_equal 30_000, ConsumptionTaxCalculator.new(year).calculate[:payable] # 100,000 × 30%
  end

  test "a method the year doesn't allow is refused" do
    year = book.fiscal_years.new(year: 2027, consumption_tax_method: :twenty_percent)

    assert_not year.valid?
    assert_equal [ "この年には選べない方式です" ], year.errors[:consumption_tax_method]
  end

  test "簡易課税 needs a 事業区分, and other methods drop it" do
    assert_not @fiscal_year.update(consumption_tax_method: :simplified)
    assert_equal [ "簡易課税の事業区分を選んでください" ], @fiscal_year.errors[:simplified_business_class]

    @fiscal_year.update!(consumption_tax_method: :standard, simplified_business_class: 3)
    assert_nil @fiscal_year.simplified_business_class
  end
end
