# frozen_string_literal: true

class Views::FiscalYears::TaxReserve < Views::Base
  def initialize(fiscal_year:, reserve:)
    @fiscal_year = fiscal_year
    @reserve = reserve
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: t(".title")), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: cashflow_fiscal_year_path(@fiscal_year), variant: :secondary, size: :sm) { t(".cashflow") }
      render Button.new(href: tax_summary_fiscal_year_path(@fiscal_year), size: :sm) { t(".tax_summary") }
    end
    render Disclaimer.new
    render EstimatedRulesNotice.new(national: @reserve[:income_tax_detail], resident: @reserve[:resident_detail], health: @reserve[:health_detail])
    render ConsumptionTaxUnsetNotice.new(fiscal_year: @fiscal_year, method: @reserve[:consumption_method])

    hero
    div(class: "mt-6") { breakdown }
    div(class: "mt-6") { notes }
  end

  private

  def hero
    render Card.new do
      div(class: "text-center py-2") do
        h2(class: "text-sm font-semibold text-muted mb-2") { t(".heading") }
        p(class: "font-display font-semibold tabular-nums text-4xl text-primary") { yen(@reserve[:total]) }
        if @reserve[:revenue].positive?
          p(class: "text-sm text-muted mt-3") do
            plain t(".share_before")
            span(class: "font-semibold text-ink") { "#{@reserve[:reserve_rate]}%" }
            plain t(".monthly_before")
            span(class: "font-semibold text-ink") { yen(@reserve[:monthly]) }
          end
        end
      end
    end
  end

  def breakdown
    render Card.new(title: t(".breakdown")) do
      @reserve[:components].each do |component|
        div(class: "flex justify-between items-center py-3 border-b border-line") do
          div do
            p(class: "text-sm text-ink") { component.label }
            p(class: "text-xs text-subtle mt-0.5") { t(".timing", timing: component.timing) }
          end
          render MoneyDisplay.new(amount: component.amount)
        end
      end

      div(class: "flex justify-between items-center pt-3 mt-2 border-t-2 border-ink") do
        span(class: "text-base font-bold text-ink") { t("common.total") }
        render MoneyDisplay.new(amount: @reserve[:total], size: :lg)
      end

      p(class: "text-xs text-muted mt-3") do
        plain t(".consumption_method.#{@reserve[:consumption_unset] ? "unset" : "set"}",
                method: FiscalYear.consumption_tax_method_label(@reserve[:consumption_method]))
      end
    end
  end

  # The rules the 住民税 estimate used (TaxRules.resident), in the note that states them.
  def resident_tax_note
    rules = TaxRules.resident(@fiscal_year.year)
    t(".resident_tax_note", rate: "#{rules.fetch(:rate_percent)}%", per_capita: yen(rules.fetch(:per_capita)),
      basic_deduction: yen(rules.fetch(:basic_deduction)))
  end

  def notes
    render Card.new(title: t(".assumptions")) do
      ul(class: "list-disc list-inside text-sm text-muted space-y-1") do
        li { resident_tax_note }
        li { t(".health_insurance_note") }
        li { t(".prepayment_note") }
        li { t(".income_tax_note") }
      end
    end
  end
end
