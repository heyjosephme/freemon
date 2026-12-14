# frozen_string_literal: true

require "test_helper"

class IncomeTaxCalculatorTest < ActiveSupport::TestCase
  # Sole proprietor, blue 65, no salary: ¥5,000,000 revenue, ¥1,000,000 expenses.
  def build_year
    fiscal_year = book.fiscal_years.create!(year: 2099, filing_type: :blue_65)
    fiscal_year.revenues.create!(client_name: "C", amount: 5_000_000, date: Date.new(2099, 6, 1))
    fiscal_year.expenses.create!(description: "E", amount: 1_000_000, category: :other, business_ratio: 100, date: Date.new(2099, 6, 1))
    fiscal_year
  end

  test "baseline computation" do
    result = IncomeTaxCalculator.new(build_year).calculate

    assert_equal 90_909, result[:consumption_tax_expense] # 5,000,000 * 10 / 110 = 454,545, 2割特例 → 20%
    assert_equal 3_259_091, result[:business_income] # 5,000,000 - 1,000,000 - 90,909 - 650,000 (青色)
    assert_equal 3_259_091, result[:total_income]
    assert_equal 2_779_000, result[:taxable_income]  # less ¥480,000 基礎控除, rounded down to ¥1,000
    assert_equal 180_400, result[:income_tax_base]   # 2,779,000 * 10% - 97,500
    assert_equal 184_188, result[:total_tax]         # + 2.1% 復興税 (3,788)
    assert_equal 184_188, result[:final_tax]
    assert_in_delta 0.10, result[:income_tax_marginal_rate], 0.0001
  end

  test "extra income deductions reduce taxable income at the margin" do
    result = IncomeTaxCalculator.new(build_year, extra_income_deductions: 800_000).calculate

    assert_equal 1_979_000, result[:taxable_income]
    # 80,000 less tax than baseline (800,000 * 10% marginal)
    assert_equal 100_400, result[:income_tax_base]
  end

  test "extra business expenses reduce business profit before the blue deduction" do
    result = IncomeTaxCalculator.new(build_year, extra_business_expenses: 1_000_000).calculate

    assert_equal 1_779_000, result[:taxable_income]
    assert_equal 88_950, result[:income_tax_base] # crosses into the 5% bracket
  end

  test "消費税 expensed when paid is not deducted in its own year" do
    fiscal_year = build_year
    fiscal_year.update!(consumption_tax_timing: :when_paid)
    result = IncomeTaxCalculator.new(fiscal_year).calculate

    assert_equal 0, result[:consumption_tax_expense]
    assert_equal 3_350_000, result[:business_income] # 5,000,000 - 1,000,000 - 650,000 (青色)
  end

  test "still callable without keyword arguments (backward compatible)" do
    assert_nothing_raised { IncomeTaxCalculator.new(build_year).calculate }
  end

  test "marginal rate is zero when there is no taxable income" do
    fiscal_year = book.fiscal_years.create!(year: 2098, filing_type: :white)
    result = IncomeTaxCalculator.new(fiscal_year).calculate

    assert_equal 0, result[:taxable_income]
    assert_in_delta 0.0, result[:income_tax_marginal_rate], 0.0001
  end

  test "tax a client withheld from a sale counts as already paid" do
    fiscal_year = build_year
    fiscal_year.revenues.sole.update!(withholding_tax: 100_000)

    result = IncomeTaxCalculator.new(fiscal_year).calculate

    assert_equal 5_000_000, result[:business_revenue] # the sale stays at the full amount
    assert_equal 184_188, result[:total_tax]          # as in the baseline
    assert_equal 0, result[:salary_tax_withheld]
    assert_equal 100_000, result[:revenue_tax_withheld]
    assert_equal 100_000, result[:tax_withheld]
    assert_equal 84_188, result[:final_tax]           # 184,188 − 100,000
  end

  test "salary and revenue withholding add up, and stay separate in the result" do
    fiscal_year = build_year
    fiscal_year.revenues.sole.update!(withholding_tax: 100_000)
    fiscal_year.create_salary_income!(gross_salary: 3_000_000, tax_withheld: 75_000, social_insurance: 420_000)

    result = IncomeTaxCalculator.new(fiscal_year).calculate

    # 給与所得 2,020,000 (3,000,000 − (30% + 80,000)) + 事業所得 3,259,091 = 5,279,091
    # less 基礎控除 480,000 and 社会保険料 420,000 → 4,379,000
    assert_equal 4_379_000, result[:taxable_income]
    assert_equal 457_714, result[:total_tax] # 4,379,000 × 20% − 427,500 = 448,300, + 2.1% (9,414)
    assert_equal 75_000, result[:salary_tax_withheld]
    assert_equal 100_000, result[:revenue_tax_withheld]
    assert_equal 175_000, result[:tax_withheld]
    assert_equal 282_714, result[:final_tax] # 457,714 − 175,000
  end

  test "withholding beyond the tax owed is refunded" do
    fiscal_year = book.fiscal_years.create!(year: 2099, filing_type: :blue_65)
    # ¥1,000,000 before tax, 10.21% withheld
    fiscal_year.revenues.create!(client_name: "C", amount: 1_100_000, withholding_tax: 102_100, date: Date.new(2099, 6, 1))

    result = IncomeTaxCalculator.new(fiscal_year).calculate

    # 1,100,000 − 消費税 20,000 (100,000 × 20%) − 青色 650,000 = 430,000, under the 基礎控除
    assert_equal 430_000, result[:business_income]
    assert_equal 0, result[:total_tax]
    assert_equal(-102_100, result[:final_tax])
  end
end
