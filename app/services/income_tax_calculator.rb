# frozen_string_literal: true

# A year's 所得税, by the rules of its 年分 (TaxRules.national): 基礎控除 by 合計所得金額,
# 給与所得控除, the brackets, the surtaxes on top (復興特別所得税, and 防衛特別所得税 from
# 2027) and the 青色申告特別控除 the year's settings allow.
class IncomeTaxCalculator
  attr_reader :fiscal_year

  def initialize(fiscal_year, extra_income_deductions: 0, extra_business_expenses: 0)
    @fiscal_year = fiscal_year
    @extra_income_deductions = extra_income_deductions
    @extra_business_expenses = extra_business_expenses
  end

  def calculate
    rules = TaxRules.national(fiscal_year.year)
    result = { year: fiscal_year.year, estimated: rules.estimated?, rules_year: rules.based_on }
    si = fiscal_year.salary_income

    # 1. Salary income (給与所得)
    result[:gross_salary] = si&.gross_salary || 0
    result[:salary_deduction] = si&.salary_deduction || 0 # by the year's table (SalaryIncome)
    result[:salary_income] = si&.salary_income_amount || 0

    # 2. Business income (事業所得)
    result[:business_revenue] = fiscal_year.total_revenue
    result[:total_expenses] = fiscal_year.total_expenses
    result[:consumption_tax_expense] = fiscal_year.consumption_tax_expense # 租税公課 (税込経理)
    result[:blue_deduction_amount] = fiscal_year.blue_deduction_limit

    business_profit_before_blue = result[:business_revenue] - result[:total_expenses] -
                                  result[:consumption_tax_expense] - @extra_business_expenses
    result[:blue_deduction_applied] = if business_profit_before_blue > 0
      [ result[:blue_deduction_amount], business_profit_before_blue ].min
    else
      0
    end
    result[:business_income] = business_profit_before_blue - result[:blue_deduction_applied]

    # 3. Loss offset (損益通算)
    if result[:business_income] < 0
      result[:loss_offset] = result[:business_income]
      result[:total_income] = [ result[:salary_income] + result[:business_income], 0 ].max
    else
      result[:loss_offset] = 0
      result[:total_income] = result[:salary_income] + result[:business_income]
    end

    # 4. Deductions (所得控除). 基礎控除 depends on 合計所得金額, which comes before any 所得控除.
    result[:basic_deduction] = TaxRules.tier(rules.fetch(:basic_deduction), result[:total_income])
    result[:social_insurance_from_salary] = si&.social_insurance || 0
    result[:additional_deductions] = fiscal_year.total_deductions_amount
    result[:total_deductions] = result[:basic_deduction] +
                                 result[:social_insurance_from_salary] +
                                 result[:additional_deductions] +
                                 @extra_income_deductions

    # 5. Taxable income (課税所得) — floored at 0, rounded down to nearest 1000
    taxable = [ result[:total_income] - result[:total_deductions], 0 ].max
    result[:taxable_income] = (taxable / 1000) * 1000

    # 6. Income tax (所得税)
    brackets = rules.fetch(:income_tax_brackets)
    result[:income_tax_base] = compute_income_tax(brackets, result[:taxable_income])
    result[:income_tax_marginal_rate] = marginal_rate(brackets, result[:taxable_income])
    # 復興特別所得税 (and 防衛特別所得税 from 2027) on the 所得税, in basis points, as one figure.
    result[:surtaxes] = rules.fetch(:surtaxes)
    result[:surtax_rate] = result[:surtaxes].values.sum / 10_000.0
    result[:surtax] = result[:income_tax_base] * result[:surtaxes].values.sum / 10_000
    result[:total_tax] = result[:income_tax_base] + result[:surtax]

    # 7. Tax already paid (源泉徴収): by the employer on salary, and by clients on sales
    result[:salary_tax_withheld] = si&.tax_withheld || 0
    result[:revenue_tax_withheld] = fiscal_year.revenue_withholding_tax
    result[:tax_withheld] = result[:salary_tax_withheld] + result[:revenue_tax_withheld]
    result[:final_tax] = result[:total_tax] - result[:tax_withheld]

    result
  end

  private

  def compute_income_tax(brackets, taxable_income)
    return 0 if taxable_income <= 0

    _, percent, deduction = bracket(brackets, taxable_income)
    taxable_income * percent / 100 - deduction
  end

  # Marginal income-tax rate at the given taxable income (the bracket rate that
  # applies to the next yen of income). Used by the tax-saving simulator.
  def marginal_rate(brackets, taxable_income)
    return 0.0 if taxable_income <= 0

    bracket(brackets, taxable_income)[1] / 100.0
  end

  def bracket(brackets, taxable_income) = brackets.find { |limit, _, _| taxable_income <= limit }
end
