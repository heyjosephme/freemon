# frozen_string_literal: true

class Views::Expenses::Index < Views::Base
  def initialize(fiscal_year:, filter:)
    @fiscal_year = fiscal_year
    @filter = filter
    @expenses = filter.results
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: fiscal_year_path(@fiscal_year)) do
      render Button.new(href: new_fiscal_year_expense_path(@fiscal_year), size: :sm) { t(".add") }
    end

    if @expenses.empty? && !@filter.active?
      render EmptyState.new(
        message: t(".empty"),
        action_text: t(".empty_action"),
        action_path: new_fiscal_year_expense_path(@fiscal_year)
      )
      return
    end

    filter_form
    filter_summary if @filter.active?
    @expenses.any? ? expense_table : no_matches
  end

  private

  def expense_table
    render Card.new do
      table(class: "min-w-full divide-y divide-line") do
        thead do
          tr do
            sort_header("date", t("common.date"))
            th(class: th_classes) { t("common.description") }
            th(class: th_classes) { t("common.category") }
            sort_header("amount", t("common.amount"), right: true)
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
                elsif expense.asset_check?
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
                div(class: "text-xs text-muted") { expense.payee } if expense.payee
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
                  a(href: edit_fiscal_year_expense_path(@fiscal_year, expense, @filter.to_params), class: "#{LINK} text-sm whitespace-nowrap") { t("common.edit") }
                  button_to t("common.delete"), fiscal_year_expense_path(@fiscal_year, expense),
                    method: :delete,
                    params: @filter.to_params, # back to the list as it is filtered now
                    class: "text-negative hover:underline underline-offset-4 text-sm whitespace-nowrap cursor-pointer",
                    data: { turbo_confirm: t(".confirm_delete", name: expense.description, amount: yen(expense.amount)) }
                end
              end
            end
          end
        end
        tfoot { @filter.active? ? filtered_totals : year_totals }
      end
    end
  end

  # What was paid and what the year deducts part ways through 家事按分 and depreciation, and
  # through assets bought in earlier years, which depreciate this year but aren't rows here.
  def year_totals
    paid = @expenses.sum(&:amount)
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

  # A filtered list totals its own rows only: nothing carried over from earlier years.
  def filtered_totals
    paid = @expenses.sum(&:amount)
    deducted = @expenses.sum(&:deduction_this_year)

    total_row(deducted == paid ? t(".filtered_total") : t(".filtered_paid_total"), paid)
    total_row(t(".filtered_deducted_total"), deducted) unless deducted == paid
  end

  # One row of search and filters. A plain GET form: the selects submit when
  # changed (auto-submit), text and amounts on Enter, and the button does it
  # for a browser without JavaScript.
  def filter_form
    form(action: fiscal_year_expenses_path(@fiscal_year), method: "get", class: "mb-4 space-y-2", data: { controller: "auto-submit" }) do
      @filter.cleared.each { |name, value| input(type: "hidden", name: name.to_s, value: value) } # keeps the sort
      div(class: "flex flex-wrap items-center gap-2") do
        input(type: "search", name: "q", value: @filter.q, placeholder: t(".filter.search"), aria_label: t(".filter.search"),
              class: "w-64 #{INPUT}")
        # A date range replaces the month, so while one is set the month can't be chosen (and says why).
        filter_select("month", t(".filter.month"), @filter.date_range? ? t(".filter.month_replaced") : t(".filter.month_any"),
                      month_choices, @filter.month, disabled: @filter.date_range?)
        filter_select("category", t("common.category"), t(".filter.category_any"), Expense.category_choices, @filter.category)
        filter_select("payment_account_id", term(:payment_source), t(".filter.payment_source_any"), payment_source_choices, @filter.payment_account_id)
        filter_select("needs", t(".filter.needs"), t(".filter.needs_any"), needs_choices, @filter.needs)
        button(type: "submit", class: Button.classes(variant: :secondary, size: :sm)) { t(".filter.submit") }
      end
      details(open: @filter.date_range? || @filter.amount_range?, class: "text-sm text-muted") do
        summary(class: "cursor-pointer w-fit") { t(".filter.more") }
        div(class: "mt-2 flex flex-wrap items-center gap-x-6 gap-y-2") do
          div(class: "flex flex-wrap items-center gap-2") do
            span { t("common.date") }
            date_field("date_from", t(".filter.date_from"), @filter.date_from)
            span { t(".filter.until") }
            date_field("date_to", t(".filter.date_to"), @filter.date_to)
          end
          div(class: "flex flex-wrap items-center gap-2") do
            span { t("common.amount") }
            amount_field("amount_min", t(".filter.amount_min"), @filter.amount_min)
            amount_field("amount_max", t(".filter.amount_max"), @filter.amount_max)
          end
        end
      end
    end
  end

  def filter_select(name, label, blank, choices, selected, disabled: false)
    select(name: name, aria_label: label, disabled: disabled, class: "max-w-full disabled:text-subtle disabled:bg-sunken #{INPUT}",
           data: { action: "change->auto-submit#submit" }) do
      option(value: "") { blank }
      choices.each do |text, value|
        option(value: value, selected: value.to_s == selected.to_s) { text }
      end
    end
  end

  def amount_field(name, label, value)
    input(type: "number", name: name, value: value, min: 0, step: 1, inputmode: "numeric", placeholder: label, aria_label: label,
          class: "w-32 #{INPUT}")
  end

  def date_field(name, label, value)
    input(type: "date", name: name, value: value&.iso8601, aria_label: label, class: INPUT)
  end

  def month_choices = (1..12).map { |month| [ l(Date.new(@fiscal_year.year, month), format: :month), month ] }

  def payment_source_choices
    choices = @filter.payment_sources
    return choices unless @filter.none_offered?

    choices + [ [ @filter.none_label || t(".filter.no_payment_source"), ExpenseFilter::NONE ] ]
  end

  # The notes the list puts beside a description, as things to look for.
  def needs_choices
    [ [ t(".receipt_needed"), "receipt" ], [ t(".no_invoice"), "no_invoice" ], [ t(".high_value"), "asset_check" ] ]
  end

  def filter_summary
    div(class: "mb-3 flex flex-wrap items-center gap-3 text-sm", id: "filter-summary") do
      span(class: "text-muted") { t(".filter.count", count: @expenses.size) }
      clear_link
    end
  end

  def clear_link
    a(href: fiscal_year_expenses_path(@fiscal_year, @filter.cleared), class: LINK) { t(".filter.clear") }
  end

  def no_matches
    render Card.new do
      div(class: "py-6 text-center", id: "no-matches") do
        p(class: "mb-3 text-muted") { t(".filter.no_matches") }
        clear_link
      end
    end
  end

  # A column the list can be ordered by: its heading is a link that sorts by
  # it, the other way round when it already does.
  def sort_header(column, label, right: false)
    current = @filter.sort == column
    direction = @filter.dir == "asc" ? "ascending" : "descending"
    th(class: right ? "#{th_classes} text-right" : th_classes, aria_sort: (direction if current)) do
      a(href: fiscal_year_expenses_path(@fiscal_year, @filter.sorted_by(column)),
        class: "inline-flex items-center gap-1 underline underline-offset-4 hover:text-ink") do
        plain label
        icon = if !current then "chevrons-up-down"
        elsif @filter.dir == "asc" then "chevron-up"
        else "chevron-down"
        end
        render Icon.new(icon, class: "h-3 w-3")
      end
    end
  end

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
