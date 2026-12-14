# frozen_string_literal: true

class Views::SalaryIncomes::Show < Views::Base
  def initialize(fiscal_year:, salary_income:)
    @fiscal_year = fiscal_year
    @salary_income = salary_income
  end

  def view_template
    render PageHeader.new(title: term(:salary_income), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: edit_fiscal_year_salary_income_path(@fiscal_year), variant: :secondary, size: :sm) { t("common.edit") }
    end

    render Card.new do
      render SummaryRow.new(label: term(:gross_salary)) do
        render MoneyDisplay.new(amount: @salary_income.gross_salary)
      end
      render SummaryRow.new(label: term(:salary_income_deduction)) do
        render MoneyDisplay.new(amount: @salary_income.salary_deduction)
      end
      render SummaryRow.new(label: term(:salary_income), highlight: true) do
        render MoneyDisplay.new(amount: @salary_income.salary_income_amount)
      end

      hr(class: "my-4")

      render SummaryRow.new(label: term(:withholding_tax)) do
        render MoneyDisplay.new(amount: @salary_income.tax_withheld)
      end
      render SummaryRow.new(label: term(:social_insurance_premiums)) do
        render MoneyDisplay.new(amount: @salary_income.social_insurance)
      end
    end
  end
end
