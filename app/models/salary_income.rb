# frozen_string_literal: true

class SalaryIncome < ApplicationRecord
  belongs_to :fiscal_year

  validates :gross_salary, presence: true, numericality: { greater_than_or_equal_to: 0, only_integer: true }
  validates :tax_withheld, presence: true, numericality: { greater_than_or_equal_to: 0, only_integer: true }
  validates :social_insurance, presence: true, numericality: { greater_than_or_equal_to: 0, only_integer: true }

  # 給与所得控除, by the year's table (TaxRules.national: salary_deduction). The formula, not
  # 所得税法別表第五's steps for salaries under ¥6,600,000, so it can be a little off there.
  def salary_deduction
    return 0 if gross_salary <= 0

    _, percent, plus = TaxRules.national(fiscal_year.year).fetch(:salary_deduction).find { |limit, _, _| gross_salary <= limit }
    gross_salary * percent / 100 + plus
  end

  # 給与所得 (salary income after deduction)
  def salary_income_amount
    [ gross_salary - salary_deduction, 0 ].max
  end
end
