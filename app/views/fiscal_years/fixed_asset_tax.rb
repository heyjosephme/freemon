# frozen_string_literal: true

# 償却資産税の概算: the 償却資産申告 due in the January after the fiscal year, asset by asset.
class Views::FiscalYears::FixedAssetTax < Views::Base
  def initialize(fiscal_year:, estimate:)
    @fiscal_year = fiscal_year
    @estimate = estimate
  end

  def view_template
    render PageHeader.new(title: t(".title", year: @estimate[:tax_year]), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: depreciation_fiscal_year_path(@fiscal_year), variant: :secondary, size: :sm) { term(:depreciation) }
    end
    render Disclaimer.new

    if @estimate[:rows].empty? && @estimate[:unvalued].empty?
      render EmptyState.new(
        message: t(".empty", date: date(@estimate[:assessed_on])),
        action_text: t(".to_expenses"),
        action_path: fiscal_year_expenses_path(@fiscal_year)
      )
      return
    end

    unvalued_warning if @estimate[:unvalued].any?
    summary
    div(class: "mt-6") { asset_table } if @estimate[:rows].any?
    div(class: "mt-6") { notes }
  end

  private

  def summary
    render Card.new do
      div(class: "text-center py-2") do
        h2(class: "text-sm font-semibold text-muted mb-2") { t(".estimated_tax", year: @estimate[:tax_year]) }
        p(class: "font-display font-semibold tabular-nums text-4xl text-primary") { yen(@estimate[:tax]) }
        p(class: "text-sm text-muted mt-3") { verdict }
      end
      div(class: "mt-4") do
        render SummaryRow.new(label: t(".total_cost"), value: @estimate[:total_cost])
        render SummaryRow.new(label: t(".total_value"), value: @estimate[:total_value])
        render SummaryRow.new(label: t(".tax_base"), value: @estimate[:tax_base])
        render SummaryRow.new(label: t(".exemption_point"), value: @estimate[:exemption_point])
        render SummaryRow.new(label: t(".tax"), value: @estimate[:tax], highlight: true)
      end
      p(class: "text-xs text-muted mt-3") do
        t(".declare_note", assessed_on: date(@estimate[:assessed_on]), declare_by: date(@estimate[:declare_by]))
      end
    end
  end

  def verdict
    if @estimate[:exempt]
      t(".verdict.exempt", threshold: yen(@estimate[:exemption_point]))
    else
      t(".verdict.taxed")
    end
  end

  def unvalued_warning
    div(class: "bg-warning-soft border border-warning-line rounded-md p-4 mb-6") do
      p(class: "text-sm text-warning") do
        strong { t(".unvalued.heading") }
        plain t(".unvalued.body")
        @estimate[:unvalued].each_with_index do |asset, index|
          plain t(".unvalued.separator") if index.positive?
          a(href: edit_fiscal_year_expense_path(asset.fiscal_year_id, asset), class: "underline underline-offset-4") do
            t(".unvalued.asset", name: asset.description, amount: yen(asset.amount))
          end
        end
      end
    end
  end

  def asset_table
    render Card.new(title: t(".declared_assets")) do
      div(class: "overflow-x-auto") do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: th_classes) { t(".name") }
              th(class: th_classes) { t(".acquired") }
              th(class: "#{th_classes} text-right") { t(".cost") }
              th(class: th_classes) { t(".income_tax_method") }
              th(class: "#{th_classes} text-right") { term(:useful_life) }
              th(class: "#{th_classes} text-right") { t(".rate") }
              th(class: "#{th_classes} text-right") { t(".value") }
            end
          end
          tbody(class: "divide-y divide-line") { @estimate[:rows].each { |row| asset_row(row) } }
          tfoot do
            tr(class: "bg-sunken font-semibold") do
              td(class: td_classes, colspan: 2) { t("common.total") }
              td(class: number_classes) { yen(@estimate[:total_cost]) }
              td(colspan: 3) { "" }
              td(class: number_classes) { yen(@estimate[:total_value]) }
            end
          end
        end
      end
    end
  end

  def asset_row(row)
    asset = row.asset
    tr do
      td(class: td_classes) { asset.description }
      td(class: td_classes) { l(asset.date, format: :year_month) }
      td(class: number_classes) { yen(asset.amount) }
      td(class: td_classes) { t("views.fiscal_years.depreciation.methods.#{asset.accounting_method}") }
      td(class: number_classes) { t(".years", count: asset.useful_life) }
      td(class: number_classes) { Kernel.format("0.%03d", row.rate) } # Phlex views have their own #format
      td(class: number_classes) do
        plain yen(row.value)
        span(class: "ml-1 text-xs text-muted") { t(".floored") } if row.floored?
      end
    end
  end

  def notes
    render Card.new(title: t(".notes.title")) do
      ul(class: "list-disc list-inside text-sm text-muted space-y-1") do
        li { t(".notes.scope") }
        li { t(".notes.small_assets") }
        li { t(".notes.valuation") }
        li { t(".notes.threshold") }
        li { t(".notes.one_municipality") }
        li { t(".notes.not_in_reserve") }
      end
    end
  end

  def date(day) = l(day, format: :full)


  def th_classes = "px-3 py-3 text-left text-xs font-medium text-muted whitespace-nowrap"

  def td_classes = "px-3 py-3 text-sm tabular-nums text-ink whitespace-nowrap"

  def number_classes = "#{td_classes} text-right tabular-nums"
end
