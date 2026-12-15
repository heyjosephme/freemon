# frozen_string_literal: true

class Views::FiscalYears::TaxSaving < Views::Base
  def initialize(fiscal_year:, simulation:)
    @fiscal_year = fiscal_year
    @sim = simulation
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: t(".title")), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: tax_reserve_fiscal_year_path(@fiscal_year), variant: :secondary, size: :sm) { t(".tax_reserve") }
      render Button.new(href: tax_summary_fiscal_year_path(@fiscal_year), size: :sm) { t(".tax_summary") }
    end
    render Disclaimer.new
    render EstimatedRulesNotice.new(national: @sim[:income_tax_detail], resident: @sim[:resident_detail])

    marginal_hero

    if @sim[:taxable_income].zero?
      div(class: "bg-info-soft border border-info-line rounded-md p-4") do
        p(class: "text-sm text-info") { t(".no_taxable_income") }
      end
      return
    end

    div(class: "mt-6 grid grid-cols-1 gap-6") do
      @sim[:results].each { |result| instrument_card(result) }
    end
  end

  private

  def marginal_hero
    pct = (@sim[:marginal_rate] * 100).round(1)
    income_pct = (@sim[:income_marginal_rate] * 100).round.to_i
    render Card.new do
      div(class: "text-center py-2") do
        h2(class: "text-sm font-semibold text-muted mb-2") { t(".marginal_rate") }
        p(class: "font-display font-semibold tabular-nums text-4xl text-primary") { "#{pct}%" }
        p(class: "text-sm text-muted mt-2") do
          t(".marginal_rate_note", rate: pct, income_rate: income_pct, resident_rate: @sim[:resident_rate_percent])
        end
      end
    end
  end

  def instrument_card(result)
    render Card.new(title: result.instrument.name) do
      p(class: "text-sm text-muted mb-4") { result.instrument.note }
      div(class: "space-y-1") do
        result.scenarios.each { |scenario| scenario_row(scenario) }
      end
    end
  end

  def scenario_row(scenario)
    div(class: "flex items-center justify-between py-2 border-b border-line") do
      div(class: "flex items-center gap-2") do
        div do
          p(class: "text-sm text-ink") { t(".monthly", amount: yen(scenario.monthly)) }
          p(class: "text-xs text-subtle") { t(".annual", amount: yen(scenario.annual)) }
        end
        render Badge.new(text: t(".maximum"), color: :indigo) if scenario.at_max
      end
      div(class: "text-right") do
        p(class: "text-base font-semibold tabular-nums text-positive") { "−#{yen(scenario.savings)}" }
        p(class: "text-xs text-subtle") { t(".effective_rate", rate: scenario.effective_rate) }
      end
    end
  end
end
