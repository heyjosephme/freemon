# frozen_string_literal: true

# A year's 減価償却費の計算, laid out like the table in the 青色申告決算書.
class Views::FiscalYears::Depreciation < Views::Base
  def initialize(fiscal_year:, assets:)
    @fiscal_year = fiscal_year
    @assets = assets
    @year = fiscal_year.year
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @year, title: t(".title")), back_path: fiscal_year_path(@fiscal_year))

    if @assets.empty?
      render EmptyState.new(
        message: t(".empty"),
        action_text: t(".to_expenses"),
        action_path: fiscal_year_expenses_path(@fiscal_year)
      )
      return
    end

    special_measure_summary if @fiscal_year.blue?

    render Card.new do
      div(class: "overflow-x-auto") do
        table(class: "min-w-full divide-y divide-line") do
          thead { header_row }
          tbody(class: "divide-y divide-line") { @assets.each { |asset| asset_row(asset) } }
          tfoot { totals_row }
        end
      end
      p(class: "mt-4 text-xs text-muted") { t(".methods_note") }
    end
  end

  private

  # How much of the 少額減価償却資産の特例's yearly allowance this year's purchases have used.
  def special_measure_summary
    used = @fiscal_year.small_asset_special_total
    cap = TaxRules::SMALL_ASSET_ANNUAL_CAP

    div(class: "mb-6") do
      render Card.new(title: term(:small_asset_special_measure)) do
        render SummaryRow.new(label: t(".special_measure.used"), value: used)
        render SummaryRow.new(label: t(".special_measure.annual_limit"), value: cap)
        render SummaryRow.new(label: t(".special_measure.remaining"), value: cap - used, highlight: true)
        p(class: "mt-3 text-xs text-muted") do
          plain t(".special_measure.note_before", citation: t(".special_measure.citation_example"))
          a(href: fixed_asset_tax_fiscal_year_path(@fiscal_year), class: LINK) { t(".special_measure.note_link") }
          plain t(".special_measure.note_after")
        end
      end
    end
  end

  def header_row
    tr do
      th(class: th_classes) { t(".name") }
      th(class: th_classes) { t(".acquired") }
      th(class: "#{th_classes} text-right") { t(".cost") }
      th(class: th_classes) { t(".method") }
      th(class: "#{th_classes} text-right") { term(:useful_life) }
      th(class: "#{th_classes} text-right") { t(".rate") }
      th(class: "#{th_classes} text-right") { t(".period_this_year") }
      th(class: "#{th_classes} text-right") { t(".charge_this_year") }
      th(class: "#{th_classes} text-right") { t(".business_share") }
      th(class: "#{th_classes} text-right") { t(".deductible_this_year") }
      th(class: "#{th_classes} text-right") { t(".closing_book_value") }
    end
  end

  def asset_row(asset)
    tr do
      td(class: td_classes) { asset.description }
      td(class: td_classes) { l(asset.date, format: :year_month) }
      td(class: number_classes) { yen(asset.amount) }
      td(class: td_classes) { t(".methods.#{asset.accounting_method}") }
      td(class: number_classes) { asset.normal_depreciation? ? t(".years", count: asset.useful_life) : "—" }
      td(class: number_classes) { rate(asset) }
      td(class: number_classes) { asset.normal_depreciation? ? "#{asset.months_in_service(@year)}/12" : "—" }
      td(class: number_classes) { yen(charge(asset)) }
      td(class: number_classes) { "#{asset.business_ratio}%" }
      td(class: number_classes) { yen(asset.deduction_for(@year)) }
      td(class: number_classes) { yen(asset.book_value_after(@year)) }
    end
  end

  def totals_row
    tr(class: "bg-sunken font-semibold") do
      td(class: td_classes, colspan: 7) { t("common.total") }
      td(class: number_classes) { yen(@assets.sum { |asset| charge(asset) }) }
      td { "" }
      td(class: number_classes) { yen(@assets.sum { |asset| asset.deduction_for(@year) }) }
      td(class: number_classes) { yen(@assets.sum { |asset| asset.book_value_after(@year) }) }
    end
  end

  def charge(asset) = asset.write_off_schedule.fetch(@year, 0)

  def rate(asset)
    if asset.normal_depreciation? then Kernel.format("0.%03d", asset.depreciation_rate) # Phlex views have their own #format
    elsif asset.lump_sum_3_year? then "1/3"
    else "—"
    end
  end


  def th_classes = "px-3 py-3 text-left text-xs font-medium text-muted whitespace-nowrap"

  def td_classes = "px-3 py-3 text-sm tabular-nums text-ink whitespace-nowrap"

  def number_classes = "#{td_classes} text-right tabular-nums"
end
