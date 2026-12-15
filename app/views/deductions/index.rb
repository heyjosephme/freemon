# frozen_string_literal: true

class Views::Deductions::Index < Views::Base
  # basic_deduction: this year's 基礎控除, which depends on the year and the income (IncomeTaxCalculator).
  def initialize(fiscal_year:, deductions:, basic_deduction:)
    @fiscal_year = fiscal_year
    @deductions = deductions
    @basic_deduction = basic_deduction
  end

  def view_template
    render PageHeader.new(title: term(:income_deductions), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: new_fiscal_year_deduction_path(@fiscal_year), size: :sm) { t(".add") }
    end

    render Card.new(title: t(".automatic")) do
      render SummaryRow.new(label: term(:basic_deduction)) do
        render MoneyDisplay.new(amount: @basic_deduction)
      end
      si = @fiscal_year.salary_income
      if si
        render SummaryRow.new(label: t(".social_insurance_from_salary")) do
          render MoneyDisplay.new(amount: si.social_insurance)
        end
      end
    end

    if @deductions.any?
      div(class: "mt-6") do
        render Card.new(title: t(".additional")) do
          table(class: "min-w-full divide-y divide-line") do
            thead do
              tr do
                th(class: th_classes) { t(".type") }
                th(class: "#{th_classes} text-right") { t("common.amount") }
                th(class: th_classes) { "" }
              end
            end
            tbody(class: "divide-y divide-line") do
              @deductions.each do |deduction|
                tr do
                  td(class: td_classes) { deduction.deduction_type_label }
                  td(class: "#{td_classes} text-right") { yen(deduction.amount) }
                  td(class: "#{td_classes} text-right") do
                    div(class: "flex gap-3 justify-end") do
                      a(href: edit_fiscal_year_deduction_path(@fiscal_year, deduction), class: "#{LINK} text-sm whitespace-nowrap") { t("common.edit") }
                      button_to t("common.delete"), fiscal_year_deduction_path(@fiscal_year, deduction),
                        method: :delete,
                        class: "text-negative hover:underline underline-offset-4 text-sm whitespace-nowrap cursor-pointer",
                        data: { turbo_confirm: t(".confirm_delete", deduction: deduction.deduction_type_label, amount: yen(deduction.amount)) }
                    end
                  end
                end
              end
            end
            tfoot do
              tr(class: "bg-sunken") do
                td(class: "#{td_classes} font-medium") { t(".additional_total") }
                td(class: "#{td_classes} text-right font-bold") { yen(@deductions.sum(:amount)) }
                td { "" }
              end
            end
          end
        end
      end
    else
      div(class: "mt-6") do
        render EmptyState.new(
          message: t(".empty"),
          action_text: t(".empty_action"),
          action_path: new_fiscal_year_deduction_path(@fiscal_year)
        )
      end
    end
  end

  private

  def th_classes
    "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  end

  def td_classes
    "px-4 py-3 text-sm tabular-nums text-ink"
  end
end
