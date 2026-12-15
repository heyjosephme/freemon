# frozen_string_literal: true

class Views::FiscalYears::TaxSummary < Views::Base
  def initialize(fiscal_year:, income_tax:, consumption_tax:)
    @fiscal_year = fiscal_year
    @it = income_tax
    @ct = consumption_tax
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: t(".title")), back_path: fiscal_year_path(@fiscal_year))
    render Disclaimer.new
    render EstimatedRulesNotice.new(national: @it)
    render ConsumptionTaxUnsetNotice.new(fiscal_year: @fiscal_year, method: @ct[:method])

    # Final result card at top
    final_result_card

    # Income tax breakdown
    div(class: "mt-6") { income_tax_section }

    # Consumption tax: the year's method, then every method for reference
    div(class: "mt-6") { consumption_tax_section }
  end

  private

  def final_result_card
    render Card.new do
      div(class: "text-center") do
        h2(class: "text-lg font-semibold text-ink mb-2") { t(".result_heading") }
        if @it[:final_tax] > 0
          p(class: "font-display font-semibold tabular-nums text-3xl text-negative") { t(".to_pay", amount: yen(@it[:final_tax])) }
        elsif @it[:final_tax] < 0
          p(class: "font-display font-semibold tabular-nums text-3xl text-positive") { t(".refund", amount: yen(-@it[:final_tax])) }
        else
          p(class: "font-display font-semibold tabular-nums text-3xl text-muted") { "¥0" }
        end
      end
    end
  end

  def income_tax_section
    render Card.new(title: t(".income_tax_heading")) do
      # Salary income
      h3(class: "text-sm font-semibold text-muted mb-2") { term(:salary_income) }
      render SummaryRow.new(label: term(:gross_salary)) { render MoneyDisplay.new(amount: @it[:gross_salary]) }
      render SummaryRow.new(label: term(:salary_income_deduction), indent: true) { render MoneyDisplay.new(amount: -@it[:salary_deduction]) }
      render SummaryRow.new(label: term(:salary_income), highlight: true) { render MoneyDisplay.new(amount: @it[:salary_income]) }

      hr(class: "my-4")

      # Business income
      h3(class: "text-sm font-semibold text-muted mb-2") { term(:business_income) }
      render SummaryRow.new(label: term(:business_revenue)) { render MoneyDisplay.new(amount: @it[:business_revenue]) }
      render SummaryRow.new(label: t(".expenses"), indent: true) { render MoneyDisplay.new(amount: -@it[:total_expenses]) }
      if @it[:consumption_tax_expense] > 0
        render SummaryRow.new(label: t(".consumption_tax_expense"), indent: true) { render MoneyDisplay.new(amount: -@it[:consumption_tax_expense]) }
      end
      render SummaryRow.new(label: term(:blue_return_special_deduction), indent: true) { render MoneyDisplay.new(amount: -@it[:blue_deduction_applied]) }
      render SummaryRow.new(label: term(:business_income), highlight: true) { render MoneyDisplay.new(amount: @it[:business_income]) }

      if @it[:loss_offset] != 0
        hr(class: "my-4")
        h3(class: "text-sm font-semibold text-muted mb-2") { term(:loss_offset) }
        render SummaryRow.new(label: t(".loss_offset_note")) { render MoneyDisplay.new(amount: @it[:loss_offset]) }
      end

      hr(class: "my-4")

      # Total income and deductions
      render SummaryRow.new(label: term(:total_income), highlight: true) { render MoneyDisplay.new(amount: @it[:total_income]) }

      h3(class: "text-sm font-semibold text-muted mt-4 mb-2") { term(:income_deductions) }
      render SummaryRow.new(label: term(:basic_deduction), indent: true) { render MoneyDisplay.new(amount: @it[:basic_deduction]) }
      render SummaryRow.new(label: t(".social_insurance_from_salary"), indent: true) { render MoneyDisplay.new(amount: @it[:social_insurance_from_salary]) }
      if @it[:additional_deductions] > 0
        render SummaryRow.new(label: t(".other_deductions"), indent: true) { render MoneyDisplay.new(amount: @it[:additional_deductions]) }
      end
      render SummaryRow.new(label: t(".total_deductions"), highlight: true) { render MoneyDisplay.new(amount: @it[:total_deductions]) }

      hr(class: "my-4")

      # Tax calculation
      render SummaryRow.new(label: term(:taxable_income)) { render MoneyDisplay.new(amount: @it[:taxable_income]) }
      render SummaryRow.new(label: t(".income_tax_amount")) { render MoneyDisplay.new(amount: @it[:income_tax_base]) }
      render SummaryRow.new(label: surtax_label, indent: true) { render MoneyDisplay.new(amount: @it[:surtax]) }
      render SummaryRow.new(label: t(".total_tax")) { render MoneyDisplay.new(amount: @it[:total_tax]) }
      render SummaryRow.new(label: t(".withheld_from_salary"), indent: true) { render MoneyDisplay.new(amount: -@it[:salary_tax_withheld]) }
      if @it[:revenue_tax_withheld].positive?
        render SummaryRow.new(label: t(".withheld_by_clients"), indent: true) { render MoneyDisplay.new(amount: -@it[:revenue_tax_withheld]) }
      end

      render SummaryRow.new(label: @it[:final_tax] >= 0 ? t(".amount_to_pay") : t(".refund_amount"), highlight: true) do
        render MoneyDisplay.new(amount: @it[:final_tax], size: :lg)
      end
    end
  end

  # 復興特別所得税, or from 2027 復興特別所得税 and 防衛特別所得税, with their rates (TaxRules).
  def surtax_label
    surtaxes = @it[:surtaxes]
    if surtaxes.key?(:defense)
      t(".surtax.reconstruction_and_defense", reconstruction_tax: term(:reconstruction_tax), defense_tax: term(:defense_tax),
        reconstruction_rate: basis_points(surtaxes.fetch(:reconstruction)), defense_rate: basis_points(surtaxes.fetch(:defense)))
    else
      t(".surtax.reconstruction", reconstruction_tax: term(:reconstruction_tax), rate: basis_points(surtaxes.fetch(:reconstruction)))
    end
  end

  def consumption_tax_section
    render Card.new(title: term(:consumption_tax)) do
      p(id: "consumption-method", class: "text-sm text-ink mb-3") do
        method = FiscalYear.consumption_tax_method_label(@ct[:method])
        plain @ct[:unset] ? t(".consumption_method_unset", method: method) : t(".consumption_method_set", method: method)
      end
      if @ct[:method] == :exempt
        p(class: "text-sm text-muted mb-3") { t(".exempt_note") }
      end
      render SummaryRow.new(label: t(".consumption_payable"), highlight: true) { render MoneyDisplay.new(amount: @ct[:payable]) }

      hr(class: "my-4")

      h3(class: "text-sm font-semibold text-muted mb-2") { t(".comparison_heading") }
      render SummaryRow.new(label: t(".output_tax")) { render MoneyDisplay.new(amount: @ct[:output_tax]) }
      render SummaryRow.new(label: term(:input_tax_credit)) { render MoneyDisplay.new(amount: @ct[:input_tax] + @ct[:transitional_credit]) }

      div(id: "consumption-methods", class: "grid grid-cols-1 md:grid-cols-2 xl:grid-cols-4 gap-4 mt-4") do
        @ct[:methods].each { |method_key, amount| method_card(method_key, amount) }
      end
      p(class: "text-xs text-muted mt-3") { t(".comparison_note") }

      if @ct[:no_invoice_tax] > 0
        p(class: "text-sm text-muted mt-4") do
          plain t(".transitional.before")
          render MoneyDisplay.new(amount: @ct[:no_invoice_tax], size: :sm)
          plain t(".transitional.middle")
          render MoneyDisplay.new(amount: @ct[:transitional_credit], size: :sm)
          plain t(".transitional.after")
        end
      end
      if @ct[:unset_invoice_tax] > 0
        p(class: "text-sm text-muted mt-2") do
          plain t(".unset_invoice.before")
          render MoneyDisplay.new(amount: @ct[:unset_invoice_tax], size: :sm)
          plain t(".unset_invoice.after")
        end
      end
    end
  end

  def method_card(method_key, amount)
    in_use = method_key == @ct[:method]
    border = in_use ? "border-2 border-primary" : "border border-line"
    div(class: "rounded-lg p-4 text-center #{border}") do
      render Badge.new(text: t(".in_use"), color: :indigo) if in_use
      h4(class: "text-sm font-medium text-ink mt-2") { FiscalYear.consumption_tax_method_label(method_key) }
      if method_key == :simplified
        p(class: "text-xs text-muted mt-1") { FiscalYear.business_class_label(@ct[:business_class]) }
      end
      if amount < 0
        p(class: "text-xl font-semibold tabular-nums text-positive mt-1") { t(".method_refund", amount: yen(-amount)) }
      else
        p(class: "text-xl font-semibold tabular-nums text-ink mt-1") { yen(amount) }
      end
    end
  end
end
