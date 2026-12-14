# frozen_string_literal: true

class Views::Revenues::Index < Views::Base
  def initialize(fiscal_year:, revenues:)
    @fiscal_year = fiscal_year
    @revenues = revenues
  end

  def view_template
    render PageHeader.new(title: term(:business_revenue), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: new_fiscal_year_revenue_path(@fiscal_year), size: :sm) { t(".add") }
    end

    if @revenues.any?
      render Card.new do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: th_classes) { t("common.date") }
              th(class: th_classes) { t("common.client") }
              th(class: "#{th_classes} text-right") { t(".amount") }
              th(class: "#{th_classes} text-right") { term(:consumption_tax) }
              th(class: th_classes) { "" }
            end
          end
          tbody(class: "divide-y divide-line") do
            @revenues.each do |revenue|
              copy_target = revenue.next_month_fiscal_year
              tr do
                td(class: "#{td_classes} whitespace-nowrap") { revenue.date.to_s }
                td(class: td_classes) { revenue.client_name }
                td(class: "#{td_classes} text-right") do
                  plain yen(revenue.amount)
                  if revenue.withholding_tax.positive?
                    p(class: "text-xs text-muted") { t(".withheld", amount: yen(revenue.withholding_tax)) }
                  end
                end
                td(class: "#{td_classes} text-right text-muted") { yen(revenue.consumption_tax_component) }
                td(class: "#{td_classes} text-right") do
                  div(class: "flex gap-3 justify-end") do
                    a(href: edit_fiscal_year_revenue_path(@fiscal_year, revenue), class: "#{LINK} text-sm whitespace-nowrap") { t("common.edit") }
                    # 複製: a copy a month later, in that month's fiscal year once it exists,
                    # opened as an inline row in the frame below.
                    if copy_target
                      a(href: new_fiscal_year_revenue_path(copy_target, from_revenue: revenue.id), title: t(".duplicate_title"),
                        data: { turbo_frame: Views::Revenues::CopyRow.frame_id(revenue) },
                        class: "#{LINK} text-sm whitespace-nowrap") { t(".duplicate") }
                    end
                    button_to t("common.delete"), fiscal_year_revenue_path(@fiscal_year, revenue),
                      method: :delete,
                      class: "text-negative hover:underline underline-offset-4 text-sm whitespace-nowrap cursor-pointer",
                      data: { turbo_confirm: t(".confirm_delete", name: revenue.client_name, amount: yen(revenue.amount)) }
                  end
                end
              end
              # Hidden while its frame is empty, so the table looks the same until 複製 fills it.
              if copy_target
                tr(class: "[&:has(turbo-frame:empty)]:hidden") do
                  td(colspan: 5, class: "px-4 pb-3") { turbo_frame(id: Views::Revenues::CopyRow.frame_id(revenue), class: "block") }
                end
              end
            end
          end
          tfoot do
            tr(class: "bg-sunken") do
              td(class: "#{td_classes} font-medium", colspan: 2) { t("common.total") }
              td(class: "#{td_classes} text-right font-bold") { yen(@revenues.sum(:amount)) }
              td(class: "#{td_classes} text-right text-muted") { yen(@revenues.sum { |r| r.consumption_tax_component }) }
              td { "" }
            end
          end
        end
      end
    else
      render EmptyState.new(
        message: t(".empty"),
        action_text: t(".empty_action"),
        action_path: new_fiscal_year_revenue_path(@fiscal_year)
      )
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
