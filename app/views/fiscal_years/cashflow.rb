# frozen_string_literal: true

class Views::FiscalYears::Cashflow < Views::Base
  def initialize(fiscal_year:, report:)
    @fiscal_year = fiscal_year
    @report = report
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: t(".title")), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: tax_reserve_fiscal_year_path(@fiscal_year), size: :sm) { t(".tax_reserve") }
    end

    totals = @report.totals
    if totals[:revenue].zero? && totals[:expense].zero?
      render EmptyState.new(
        message: t(".empty"),
        action_text: t(".back_to_dashboard"),
        action_path: fiscal_year_path(@fiscal_year)
      )
      return
    end

    summary_cards(totals)
    monthly_chart_card
    breakdown_cards
  end

  private

  def summary_cards(totals)
    div(class: "grid grid-cols-1 md:grid-cols-3 gap-4 mb-6") do
      tile(t(".cash_in"), totals[:revenue], "text-primary")
      tile(t(".cash_out"), totals[:expense], "text-negative")
      tile(t(".net"), totals[:net], totals[:net] >= 0 ? "text-positive" : "text-negative")
    end
  end

  def tile(label, amount, color)
    render Card.new do
      p(class: "text-sm text-muted mb-1") { label }
      p(class: "font-display font-semibold tabular-nums text-2xl #{color}") { yen(amount) }
    end
  end

  def monthly_chart_card
    div(class: "mb-6") do
      render Card.new(title: t(".monthly")) do
        legend
        render Components::Charts::MonthlyCashflow.new(months: @report.months)
        p(class: "text-xs text-subtle mt-3") { t(".note") }
      end
    end
  end

  def legend
    div(class: "flex flex-wrap gap-4 mb-4 text-xs text-muted") do
      legend_item("bg-primary", t(".cash_in"))
      legend_item("bg-negative", t(".cash_out"))
      legend_item("bg-ink", t(".cumulative"))
    end
  end

  def legend_item(color, label)
    div(class: "flex items-center gap-1.5") do
      span(class: "inline-block w-3 h-3 rounded-sm #{color}")
      plain label
    end
  end

  def breakdown_cards
    div(class: "grid grid-cols-1 md:grid-cols-2 gap-6") do
      render Card.new(title: t(".by_client")) do
        render Components::Charts::ProportionBars.new(slices: @report.by_client, color: "bg-primary")
      end
      render Card.new(title: t(".by_category")) do
        render Components::Charts::ProportionBars.new(slices: @report.by_category, color: "bg-negative")
      end
    end
  end
end
