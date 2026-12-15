# frozen_string_literal: true

require "test_helper"

class FiscalYearTest < ActiveSupport::TestCase
  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2025)
  end

  test "filing deadlines open on January 1st after the year ends" do
    assert_empty @fiscal_year.open_filing_deadlines(Date.new(2025, 12, 31))
    # 2026-03-15 is a Sunday, so 所得税 is due on Monday the 16th (TaxRules.filing_deadlines).
    assert_equal({ income_tax: Date.new(2026, 3, 16), consumption_tax: Date.new(2026, 3, 31) },
                 @fiscal_year.open_filing_deadlines(Date.new(2026, 1, 1)))
  end

  test "each deadline drops off once it has passed" do
    assert_equal [ :income_tax, :consumption_tax ], @fiscal_year.open_filing_deadlines(Date.new(2026, 3, 16)).keys
    assert_equal [ :consumption_tax ], @fiscal_year.open_filing_deadlines(Date.new(2026, 3, 17)).keys
    assert_empty @fiscal_year.open_filing_deadlines(Date.new(2026, 4, 1))
  end

  test "a year's expenses count depreciation of assets bought in earlier years" do
    later = book.fiscal_years.create!(year: 2026)
    @fiscal_year.expenses.create!(description: "コーヒー", amount: 1_000, category: :other, date: Date.new(2025, 3, 1))
    @fiscal_year.expenses.create!(description: "PC", amount: 500_000, category: :equipment, kind: :asset,
                                  accounting_method: :normal_depreciation, useful_life: 4, date: Date.new(2025, 7, 15))
    later.expenses.create!(description: "コーヒー", amount: 2_000, category: :other, date: Date.new(2026, 3, 1))

    assert_equal 1_000 + 62_500, @fiscal_year.total_expenses
    assert_equal 2_000 + 125_000, later.total_expenses
  end

  test "accrued 消費税 is this year's 租税公課" do
    @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
    @fiscal_year.expenses.create!(description: "家賃", amount: 300_000, category: :office, date: Date.new(2025, 6, 1))
    later = book.fiscal_years.create!(year: 2026)

    assert_equal 20_000, @fiscal_year.consumption_tax_payable # 1,100,000 × 10 / 110 × 20% (2割特例)
    assert_equal 20_000, @fiscal_year.consumption_tax_expense
    assert_equal 1_100_000 - 300_000, @fiscal_year.business_profit, "the dashboard figure is before 消費税"
    assert_equal 0, later.consumption_tax_expense
  end

  test "消費税 expensed when paid moves to the following year, on top of that year's own" do
    @fiscal_year.update!(consumption_tax_timing: :when_paid)
    @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
    later = book.fiscal_years.create!(year: 2026)
    later.revenues.create!(client_name: "取引先", amount: 550_000, date: Date.new(2026, 6, 1))

    assert_equal 0, @fiscal_year.consumption_tax_expense
    assert_equal 20_000 + 10_000, later.consumption_tax_expense # 2025's, paid in 2026, plus 2026's accrued
  end

  test "new entries start today in the current year, else on January 1st" do
    travel_to Date.new(2026, 6, 15) do
      assert_equal Date.new(2026, 6, 15), book.fiscal_years.new(year: 2026).default_entry_date
      assert_equal Date.new(2025, 1, 1), @fiscal_year.default_entry_date
    end
  end

  test "home is this year, else the most recent earlier year, else the latest" do
    travel_to Date.new(2026, 6, 1) do
      assert_equal @fiscal_year, FiscalYear.home

      future = book.fiscal_years.create!(year: 2033)
      assert_equal @fiscal_year, FiscalYear.home, "an earlier year beats a future one"

      current = book.fiscal_years.create!(year: 2026)
      assert_equal current, FiscalYear.home

      current.destroy
      @fiscal_year.destroy
      assert_equal future, FiscalYear.home
    end
  end

  test "a new year copies this year's settings" do
    @fiscal_year.update!(bookkeeping: :simplified, submission: :paper, consumption_tax_timing: :when_paid,
                         consumption_tax_method: :simplified, simplified_business_class: 4)

    assert_equal({ blue_return: true, bookkeeping: "simplified", submission: "paper", consumption_tax_timing: "when_paid",
                   consumption_tax_method: "simplified", simplified_business_class: 4 }, @fiscal_year.settings_for(2026))
  end

  test "a 消費税 method the new year doesn't allow is left unset, to be asked again" do
    year = book.fiscal_years.create!(year: 2026, consumption_tax_method: :twenty_percent)

    settings = year.settings_for(2027)
    assert_nil settings[:consumption_tax_method] # the 2割特例 ended with 2026
    assert book.fiscal_years.create!(year: 2027, **settings).consumption_tax_unset?
  end
end
