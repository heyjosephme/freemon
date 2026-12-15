# frozen_string_literal: true

require "test_helper"

# 給与所得控除 by 年分 (TaxRules.national). NTA No.1410.
class SalaryIncomeTest < ActiveSupport::TestCase
  def deduction(year, gross_salary)
    fiscal_year = book.fiscal_years.find_or_create_by!(year:)
    fiscal_year.build_salary_income(gross_salary:, tax_withheld: 0, social_insurance: 0).salary_deduction
  end

  test "2024: 55万 up to 162.5万, then 40% − 10万 up to 180万" do
    assert_equal 550_000, deduction(2024, 1_625_000)
    assert_equal 580_000, deduction(2024, 1_700_000) # 1,700,000 × 40% − 100,000
    assert_equal 980_000, deduction(2024, 3_000_000) # × 30% + 80,000
    assert_equal 1_950_000, deduction(2024, 10_000_000)
  end

  test "2025: 65万 up to 190万" do
    assert_equal 650_000, deduction(2025, 1_625_000)
    assert_equal 650_000, deduction(2025, 1_900_000)
    assert_equal 650_003, deduction(2025, 1_900_010) # × 30% + 80,000 (rounded down)
  end

  test "2026 and 2027: 74万 up to 220万, 19万 more than the app gave at ¥1,625,000" do
    assert_equal 740_000, deduction(2026, 1_625_000) # was 550,000
    assert_equal 740_000, deduction(2026, 2_200_000)
    assert_equal 980_000, deduction(2026, 3_000_000) # unchanged above 220万
    assert_equal 740_000, deduction(2027, 2_000_000)
  end

  test "給与所得 is never negative" do
    fiscal_year = book.fiscal_years.create!(year: 2026)
    assert_equal 0, fiscal_year.build_salary_income(gross_salary: 500_000, tax_withheld: 0, social_insurance: 0).salary_income_amount
  end
end
