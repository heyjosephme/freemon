# frozen_string_literal: true

# The 定期経費 templates. Their due months show up on each year's dashboard.
class Views::RecurringExpenses::Index < Views::Base
  def initialize(recurring_expenses:)
    @recurring_expenses = recurring_expenses
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: root_path) do
      render Button.new(href: new_recurring_expense_path, size: :sm) { t(".add") }
    end

    if @recurring_expenses.empty?
      render EmptyState.new(
        message: t(".empty"),
        action_text: t(".empty_action"),
        action_path: new_recurring_expense_path
      )
      return
    end

    render Card.new do
      div(class: "overflow-x-auto") do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: th_classes) { t("common.description") }
              th(class: th_classes) { t("common.category") }
              th(class: "#{th_classes} text-right") { t("common.amount") }
              th(class: "#{th_classes} text-right") { t(".business_ratio") }
              th(class: th_classes) { t(".payment_day") }
              th(class: th_classes) { t(".period") }
              th(class: th_classes) { "" }
            end
          end
          tbody(class: "divide-y divide-line") do
            @recurring_expenses.each { |template| template_row(template) }
          end
        end
      end
      p(class: "mt-4 text-xs text-muted") do
        t(".note")
      end
    end
  end

  private

  def template_row(template)
    tr do
      td(class: td_classes) do
        plain template.description
        span(class: "ml-2") { render Badge.new(text: t(".ended"), color: :gray) } if template.ended?
      end
      td(class: td_classes) { render Badge.new(text: Expense.category_label(template.category), color: :gray) }
      td(class: "#{td_classes} text-right") { template.fixed_amount? ? yen(template.amount) : t(".amount_varies") }
      td(class: "#{td_classes} text-right") { "#{template.business_ratio}%" }
      td(class: td_classes) { template.schedule_label }
      td(class: td_classes) { template.period_label }
      td(class: "#{td_classes} text-right") do
        div(class: "flex gap-3 justify-end") do
          a(href: edit_recurring_expense_path(template), class: "#{LINK} text-sm whitespace-nowrap") { t("common.edit") }
          button_to t("common.delete"), recurring_expense_path(template),
            method: :delete,
            class: "text-negative hover:underline underline-offset-4 text-sm whitespace-nowrap cursor-pointer",
            data: { turbo_confirm: t(".confirm_delete", name: template.description) }
        end
      end
    end
  end


  def th_classes
    "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  end

  def td_classes
    "px-4 py-3 text-sm tabular-nums text-ink whitespace-nowrap"
  end
end
