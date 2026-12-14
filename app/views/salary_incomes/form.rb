# frozen_string_literal: true

class Views::SalaryIncomes::Form < Views::Base
  def initialize(fiscal_year:, salary_income:)
    @fiscal_year = fiscal_year
    @salary_income = salary_income
  end

  def view_template
    url = @salary_income.persisted? ? fiscal_year_salary_income_path(@fiscal_year) : fiscal_year_salary_income_path(@fiscal_year)
    method = @salary_income.persisted? ? :patch : :post

    form_with(model: @salary_income, url: url, method: method, class: "max-w-2xl space-y-6") do |f|
      render Card.new(title: t(".heading")) do
        p(class: "text-sm text-muted mb-4") { t(".intro") }

        field(:gross_salary, f, term(:gross_salary), hint: t(".gross_salary_hint"))
        field(:tax_withheld, f, term(:withholding_tax), hint: t(".tax_withheld_hint"))
        field(:social_insurance, f, term(:social_insurance_premiums), hint: t(".social_insurance_hint"))

        div(class: "flex gap-3 pt-4") do
          f.submit(@salary_income.persisted? ? t("common.update") : t("common.register"),
            class: Button.classes)
          a(href: fiscal_year_path(@fiscal_year),
            class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end

  private

  def field(attr, f, label, hint: nil)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.number_field attr, min: 0, class: input_classes, placeholder: "¥"
      if hint
        p(class: "mt-1 text-sm text-muted") { hint }
      end
      @salary_income.errors[attr].each do |error|
        p(class: "mt-1 text-sm text-negative") { error }
      end
    end
  end

  def input_classes
    "block w-full #{INPUT}"
  end
end
