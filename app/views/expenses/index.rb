# frozen_string_literal: true

class Views::Expenses::Index < Views::Base
  def initialize(fiscal_year:, expenses:)
    @fiscal_year = fiscal_year
    @expenses = expenses
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: new_fiscal_year_expense_path(@fiscal_year), size: :sm) { t(".add") }
    end

    if @expenses.any?
      render Card.new do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: th_classes) { t("common.date") }
              th(class: th_classes) { t("common.description") }
              th(class: th_classes) { t("common.category") }
              th(class: "#{th_classes} text-right") { t("common.amount") }
              th(class: th_classes) { "" }
            end
          end
          tbody(class: "divide-y divide-line") do
            @expenses.each do |expense|
              tr do
                td(class: "#{td_classes} whitespace-nowrap") { expense.date.to_s }
                td(class: td_classes) do
                  plain expense.description
                  if expense.asset?
                    span(class: "ml-2 text-xs text-primary") { "(#{expense.asset_summary})" }
                  elsif expense.high_value?
                    span(class: "ml-2 text-xs text-warning") { "(#{t(".high_value")})" }
                  end
                  if expense.invoice_eligible == false # unset (nil) isn't flagged
                    span(class: "ml-2 text-xs text-warning") { "(#{t(".no_invoice")})" }
                  end
                  span(class: "ml-2 text-xs text-subtle") { "(#{t(".recurring")})" } if expense.recurring_expense_id
                  if expense.online?
                    span(class: "ml-2 text-xs text-subtle") { "(#{expense.purchase_channel_label})" }
                  elsif expense.receipt_missing?
                    span(class: "ml-2 text-xs text-warning") { "(#{t(".receipt_needed")})" }
                  end
                end
                td(class: td_classes) do
                  render Badge.new(text: expense.category_label, color: :gray)
                end
                td(class: "#{td_classes} text-right whitespace-nowrap") do
                  plain yen(expense.amount)
                  note = deduction_note(expense)
                  div(class: "text-xs text-muted") { note } if note
                end
                td(class: "#{td_classes} text-right") do
                  div(class: "flex gap-3 justify-end") do
                    a(href: edit_fiscal_year_expense_path(@fiscal_year, expense), class: "#{LINK} text-sm whitespace-nowrap") { t("common.edit") }
                    button_to t("common.delete"), fiscal_year_expense_path(@fiscal_year, expense),
                      method: :delete,
                      class: "text-negative hover:underline underline-offset-4 text-sm whitespace-nowrap cursor-pointer",
                      data: { turbo_confirm: t(".confirm_delete", name: expense.description, amount: yen(expense.amount)) }
                  end
                end
              end
            end
          end
          tfoot do
            # What was paid and what the year deducts part ways through 家事按分 and depreciation, and
            # through assets bought in earlier years, which depreciate this year but aren't rows here.
            paid = @expenses.sum(:amount)
            deducted = @fiscal_year.total_expenses
            carried = deducted - @expenses.sum(&:deduction_this_year)
            split = carried.positive? || deducted != paid

            total_row(split ? t(".paid_total") : t("common.total"), paid)
            if carried.positive?
              tr do
                td(class: "#{td_classes} text-muted", colspan: 3) do
                  a(href: depreciation_fiscal_year_path(@fiscal_year), class: "hover:text-primary") { t(".carried_depreciation") }
                end
                td(class: "#{td_classes} text-right") { yen(carried) }
                td { "" }
              end
            end
            total_row(t(".deducted_total"), deducted) if split
          end
        end
      end
    else
      render EmptyState.new(
        message: t(".empty"),
        action_text: t(".empty_action"),
        action_path: new_fiscal_year_expense_path(@fiscal_year)
      )
    end
  end

  private

  def total_row(label, amount)
    tr(class: "bg-sunken") do
      td(class: "#{td_classes} font-medium", colspan: 3) { label }
      td(class: "#{td_classes} text-right font-bold") { yen(amount) }
      td { "" }
    end
  end

  # Under the amount, only where the year deducts something else: 家事按分, or an asset's share for the year.
  def deduction_note(expense)
    deducted = expense.deduction_this_year
    return if deducted == expense.amount

    ratio = expense.business_ratio
    if !expense.depreciable?
      t(".apportioned", ratio: ratio, amount: yen(deducted))
    elsif ratio == 100
      t(".written_off", amount: yen(deducted))
    else
      write_off = expense.write_off_schedule.fetch(@fiscal_year.year, 0)
      t(".written_off_apportioned", write_off: yen(write_off), ratio: ratio, amount: yen(deducted))
    end
  end

  def th_classes
    "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  end

  def td_classes
    "px-4 py-3 text-sm tabular-nums text-ink"
  end
end
