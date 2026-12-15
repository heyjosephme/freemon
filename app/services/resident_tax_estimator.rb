# frozen_string_literal: true

# Estimates 住民税 (resident tax) for a fiscal year from an IncomeTaxCalculator
# result hash, by the rules of the 年度 it is levied in (TaxRules.resident: the
# year after). This is a 概算 (estimate): resident tax has its own 基礎控除 (¥430,000
# where 所得税's is higher), only the common case of 調整控除 is modelled, and the
# 非課税 line isn't. 給与所得 is 所得税's, whose 給与所得控除 is the same as 住民税's
# a 年度 later. Rates are 特別区's (区民税 6% + 都民税 4%).
#
# All integer arithmetic — no floats — so results are exact.
class ResidentTaxEstimator
  def initialize(income_tax_result, extra_income_deductions: 0)
    @it = income_tax_result
    @extra_income_deductions = extra_income_deductions
  end

  def calculate
    rules = TaxRules.resident(@it.fetch(:year))
    deductions = rules.fetch(:basic_deduction) +
                 @it[:social_insurance_from_salary] +
                 @it[:additional_deductions] +
                 @extra_income_deductions

    taxable = [ @it[:total_income] - deductions, 0 ].max
    taxable = taxable / 1000 * 1000 # round down to nearest ¥1,000

    income_levy = [ taxable * rules.fetch(:rate_percent) / 100 - rules.fetch(:adjustment_credit), 0 ].max
    per_capita = taxable.positive? ? rules.fetch(:per_capita) : 0

    {
      estimated: rules.estimated?,
      rules_year: rules.based_on,
      rate_percent: rules.fetch(:rate_percent),
      taxable: taxable,
      income_levy: income_levy,
      per_capita: per_capita,
      total: income_levy + per_capita
    }
  end
end
