# frozen_string_literal: true

# A fiscal year's dashboard, for someone who comes back every week or month to
# enter a batch: where the year stands (事業利益, 売上, 経費, 納税準備 and the twelve
# months), then what has piled up since the last visit, then entry with the latest
# entries under it. The once-a-year 給与所得 and 所得控除 come last; reports are in
# the sidebar.
class Views::FiscalYears::Show < Views::Base
  RECENT_EXPENSES = 8
  RECENT_REVENUES = 3

  # entry_date: the date of the expense just added from here, so the next one in
  # the batch starts on the same day.
  # payment_account: 支払元 the quick-add row starts on (the last one used, else the book's default).
  # unreceived: the book's sales up to this year that haven't been paid.
  # received_notice: the one-time note for books whose sales predate 入金.
  def initialize(fiscal_year:, reserve:, months:, filing_year: nil, start_current_year: false, recurring_bills: [], entry_date: nil,
                 payment_account: nil, unreceived: [], received_notice: false)
    @fiscal_year = fiscal_year
    @reserve = reserve
    @months = months
    @filing_year = filing_year
    @start_current_year = start_current_year
    @recurring_bills = recurring_bills
    @entry_date = entry_date if entry_date&.year == fiscal_year.year
    @payment_account = payment_account
    @unreceived = unreceived
    @received_notice = received_notice
  end

  def view_template
    div(class: "mb-6 flex flex-wrap items-center gap-3") do
      h1(class: "font-display text-3xl font-semibold tracking-wide text-ink") { t("common.year", year: @fiscal_year.year) }
      render Badge.new(text: @fiscal_year.filing_label, color: @fiscal_year.white? ? :gray : :indigo)
      render Badge.new(text: t(".this_year"), color: :green) if current_year?
    end

    filing_banner
    start_year_banner
    received_notice
    render ConsumptionTaxUnsetNotice.new(fiscal_year: @fiscal_year, method: @reserve[:consumption_method])
    year_summary
    catch_up

    div(class: "grid grid-cols-1 lg:grid-cols-5 items-start gap-6 mb-6") do
      div(class: "lg:col-span-3") { expense_section }
      div(class: "lg:col-span-2") { revenue_section }
    end

    div(class: "grid grid-cols-1 md:grid-cols-2 gap-6") do
      salary_summary
      deduction_summary
    end
  end

  private

  def current_year? = @fiscal_year.year == FiscalYear.current_year

  def filing_banner
    return unless @filing_year

    deadlines = @filing_year.open_filing_deadlines.map do |tax, date|
      t(".filing.deadline", tax: term(tax), date: l(date, format: :month_day_in_text))
    end.join(t(".list_separator"))
    div(class: "mb-6") do
      a(href: tax_summary_fiscal_year_path(@filing_year), class: "block") do
        div(class: "rounded-lg border border-warning-line bg-warning-soft px-5 py-4 flex items-center justify-between gap-4 hover:border-warning transition-colors") do
          div do
            p(class: "text-sm font-semibold text-warning") { t(".filing.title", year: @filing_year.year) }
            p(class: "text-xs text-warning mt-0.5") { t(".filing.deadlines", deadlines: deadlines) }
          end
          span(class: "text-sm font-medium text-warning whitespace-nowrap") { t(".filing.link") }
        end
      end
    end
  end

  def start_year_banner
    return unless @start_current_year

    year = FiscalYear.current_year
    div(class: "mb-6 rounded-lg border border-positive-line bg-positive-soft px-5 py-4 flex items-center justify-between gap-4") do
      div do
        p(class: "text-sm font-semibold text-positive") { t(".start_year.title", year: year) }
        p(class: "text-xs text-positive mt-0.5") { t(".start_year.note", filing_type: @fiscal_year.filing_label) }
      end
      # The new year copies the latest year's settings (FiscalYearsController#create).
      button_to t(".start_year.button", year: year), fiscal_years_path,
        params: { fiscal_year: { year: year } },
        class: Button.classes(size: :sm)
    end
  end

  # Once, for a book that had sales before 入金 was recorded: they were all
  # taken as paid on their own date. Shown until it is dismissed.
  def received_notice
    return unless @received_notice

    div(id: "received-notice", class: "mb-6 rounded-lg border border-info-line bg-info-soft px-5 py-4 flex items-start justify-between gap-4") do
      div do
        p(class: "text-sm font-semibold text-info") { t(".received_notice.title") }
        p(class: "text-xs text-info mt-0.5") { t(".received_notice.body", deposits: term(:ordinary_deposits)) }
      end
      button_to t(".received_notice.dismiss"), dismiss_received_notice_book_path(@fiscal_year.book),
        class: "text-sm font-medium text-info underline underline-offset-4 whitespace-nowrap cursor-pointer"
    end
  end

  # Where the year stands: the result on the left, what it's made of and the twelve
  # months on the right.
  def year_summary
    section(id: "year-summary", class: "mb-6 grid grid-cols-1 rounded-lg border border-line bg-surface lg:grid-cols-5") do
      div(class: "p-6 lg:col-span-2") { business_profit }
      div(class: "border-t border-line p-6 lg:col-span-3 lg:border-l lg:border-t-0") do
        div(class: "grid grid-cols-2 gap-4 sm:grid-cols-3") do
          revenue_stat
          expense_stat
          reserve_stat
        end
        monthly_chart
      end
    end
  end

  def revenue_stat
    stat(t(".revenue"), yen(@fiscal_year.total_revenue)) { t(".entries", count: @fiscal_year.revenues.count) }
  end

  def expense_stat
    expenses = @fiscal_year.expenses
    stat(t(".expenses"), yen(@fiscal_year.total_expenses), id: "expense-totals") do
      plain "#{t(".after_apportionment")} · #{t(".entries", count: expenses.count)}"
      if current_year?
        br
        plain t(".this_month", amount: yen(expenses.where(date: Date.current.all_month).sum(:amount)))
      end
    end
  end

  # 所得税・消費税・住民税・国保 together, once there is income to tax.
  def reserve_stat
    unless @fiscal_year.total_revenue.positive? || @fiscal_year.salary_income.present?
      return stat(t(".reserve"), "—") { t(".reserve_empty") }
    end

    stat(t(".reserve"), yen(@reserve[:total]), href: tax_reserve_fiscal_year_path(@fiscal_year)) do
      plain "#{t(".reserve_rate", rate: @reserve[:reserve_rate])} · " if @reserve[:revenue].positive?
      plain t(".breakdown_link")
      # The reserve page says which rules are another year's (EstimatedRulesNotice).
      span(id: "reserve-estimated", class: "block") { t(".reserve_estimated") } if @reserve[:estimated]
    end
  end

  def stat(label, value, id: nil, href: nil, &detail)
    div(id: id, class: "min-w-0") do
      p(class: "text-xs text-muted") { label }
      p(class: "mt-1 text-xl font-semibold tabular-nums text-ink") { value }
      if href
        a(href: href, class: "mt-0.5 block text-xs #{LINK}", &detail)
      else
        p(class: "mt-0.5 text-xs text-muted", &detail)
      end
    end
  end

  # Cash in and out by month at full amounts (実額), unlike the 按分後 figure above.
  def monthly_chart
    div(class: "mt-6") do
      div(class: "mb-1 flex flex-wrap items-center justify-between gap-2 text-xs text-muted") do
        div(class: "flex items-center gap-4") do
          legend_item("bg-primary", t(".cash_in"))
          legend_item("bg-negative", t(".cash_out"))
        end
        a(href: cashflow_fiscal_year_path(@fiscal_year), class: LINK) { t(".cashflow_link") }
      end
      render Components::Charts::MonthlyCashflow.new(months: @months, height: 150, cumulative: false,
                                                     current_month: (Date.current.month if current_year?))
    end
  end

  def legend_item(color, text)
    span(class: "inline-flex items-center gap-1.5") do
      span(class: "inline-block h-2.5 w-2.5 rounded-sm #{color}")
      plain text
    end
  end

  # What has piled up since the last visit: how far entry has got, the 定期経費 bills
  # not recorded yet, months with no 売上, and paper receipts still to attach.
  def catch_up
    notes = catch_up_notes
    div(class: "mb-6") do
      render Card.new do
        div(id: "catch-up") do
          div(class: "flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 mb-3") do
            h2(class: "text-base font-semibold text-ink") { t(".catch_up.title") }
            p(class: "text-xs text-muted") { entered_through }
          end
          recurring_bills
          unreceived_sales
          if notes.any?
            ul(class: "divide-y divide-line text-sm") do
              notes.each { |note| li(class: "flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 py-2", &note) }
            end
          elsif @recurring_bills.empty? && @unreceived.empty? && !@fiscal_year.book.recurring_expenses.exists?
            p(class: "text-sm text-muted") { t(".catch_up.nothing") }
          end
        end
      end
    end
  end

  def entered_through
    expenses = @fiscal_year.expenses.maximum(:date)
    revenues = @fiscal_year.revenues.maximum(:date)
    last = []
    last << t(".catch_up.expenses_through", date: l(expenses, format: :month_day_in_text)) if expenses
    last << t(".catch_up.revenues_through", date: l(revenues, format: :month_day_in_text)) if revenues
    return t(".catch_up.no_entries") if last.empty?

    t(".catch_up.entered", entries: last.join(" · "))
  end

  def catch_up_notes
    notes = []
    if (months = months_without_revenue).any?
      notes << proc do
        span(class: "text-ink") do
          span(class: "text-warning") { t(".catch_up.months_without_revenue") }
          plain months.map { |month| l(Date.new(@fiscal_year.year, month), format: :month) }.join(t(".list_separator"))
        end
        a(href: new_fiscal_year_revenue_path(@fiscal_year, return_to: "dashboard"), class: LINK) { t(".catch_up.add_revenue") }
      end
    end
    if (count = receipts_missing).positive?
      notes << proc do
        span(class: "text-ink") do
          span(class: "text-warning") { t(".catch_up.receipts_missing") }
          plain t(".catch_up.count", count: count)
        end
        a(href: fiscal_year_expenses_path(@fiscal_year), class: LINK) { t(".catch_up.check_expenses") }
      end
    end
    notes
  end

  # Finished months with no 売上, from the first month that has any. Only while the
  # year is still being entered: this year, or last year until its 確定申告 is filed.
  def months_without_revenue
    return [] unless current_year? || @filing_year == @fiscal_year

    # By the sale's own date: the chart's months are when money came in, which can be later or not yet.
    with_sales = @fiscal_year.revenues.pluck(:date).map(&:month).uniq
    last = current_year? ? Date.current.month - 1 : 12
    return [] if with_sales.empty?

    (with_sales.min..last).to_a - with_sales
  end

  # In-person expenses with no photo of the paper receipt (Expense#receipt_missing?).
  def receipts_missing = @fiscal_year.expenses.in_person.where.missing(:receipts_attachments).count

  def expense_section
    expenses = @fiscal_year.expenses
    render Card.new do
      section_header(t(".expenses")) do
        render Button.new(href: new_fiscal_year_expense_path(@fiscal_year, return_to: "dashboard"), variant: :secondary, size: :sm) { t(".detailed_entry") }
      end
      quick_add_expense

      recent_entries(
        id: "recent-expenses", label: :description, empty: t(".no_expenses"),
        records: expenses.order(date: :desc, id: :desc).limit(RECENT_EXPENSES), by_month: true,
        edit_path: ->(expense) { edit_fiscal_year_expense_path(@fiscal_year, expense, return_to: "dashboard") }
      )
      list_link(fiscal_year_expenses_path(@fiscal_year))
    end
  end

  # Two short rows for routine expenses: 按分率 stays 100% and インボイス 未設定.
  # Anything more (receipts, 按分) goes through 詳細入力. After an add, the date stays
  # and 内容 takes the focus, ready for the next one.
  def quick_add_expense
    form_with(model: Expense.new(date: @entry_date || @fiscal_year.default_entry_date), url: fiscal_year_expenses_path(@fiscal_year),
              id: "quick-add-expense", class: "space-y-2 mb-5") do |f|
      input(type: "hidden", name: "return_to", value: "dashboard")
      div(class: "flex flex-wrap gap-2") do
        f.label :date, t("common.date"), class: "sr-only"
        f.date_field :date, required: true, class: "#{INPUT} w-40"
        f.label :description, t("common.description"), class: "sr-only"
        f.text_field :description, required: true, placeholder: t("common.description"), autofocus: @entry_date.present?, class: "#{INPUT} min-w-0 flex-1 basis-40"
        f.label :amount, t(".amount_with_tax"), class: "sr-only"
        f.number_field :amount, required: true, min: 1, placeholder: t(".amount_with_tax"), class: "#{INPUT} w-36"
      end
      div(class: "flex flex-wrap items-center gap-2") do
        f.label :category, t("common.category"), class: "sr-only"
        f.select :category, Expense.category_choices, {}, class: "#{INPUT} w-44"
        f.label :purchase_channel, t(".purchase_channel"), class: "sr-only"
        f.select :purchase_channel, Expense.enum_choices(:purchase_channel), {}, class: "#{INPUT} w-36"
        f.label :payment_account_id, term(:payment_source), class: "sr-only"
        f.select :payment_account_id, @fiscal_year.book.payment_source_choices(current: @payment_account, plain: @payment_account.nil? ? true : :auto),
          { selected: @payment_account&.id }, title: term(:payment_source), class: "#{INPUT} w-44"
        f.submit t("common.add"), class: "ml-auto #{Button.classes(size: :sm)}"
      end
    end
  end

  # 定期経費 due through this month and not recorded yet. Fixed amounts come filled
  # in and varying ones wait for theirs; each row records only when its button is
  # pressed, never on page load.
  def recurring_bills
    if @recurring_bills.empty?
      return unless @fiscal_year.book.recurring_expenses.exists?

      p(id: "recurring-bills", class: "mb-2 text-sm text-muted") do
        plain t(".recurring.none_pending")
        whitespace
        a(href: recurring_expenses_path, class: LINK) { t(".recurring.manage") }
      end
      return
    end

    div(id: "recurring-bills", class: "mb-3 rounded-md border border-warning-line bg-warning-soft px-3 py-2") do
      div(class: "flex items-center justify-between gap-3") do
        h3(class: "text-sm font-semibold text-warning") { t(".recurring.pending", count: @recurring_bills.size) }
        a(href: recurring_expenses_path, class: "text-xs #{LINK}") { t(".recurring.manage_link") }
      end
      # A backlog (after months away, or a template started long ago) scrolls inside the box
      # rather than pushing the rest of the dashboard down.
      ul(class: "max-h-96 overflow-y-auto divide-y divide-warning-line") { @recurring_bills.each { |bill| recurring_bill(bill) } }
      record_all_fixed_bills
    end
  end

  # Sales not paid yet (売掛金), the book's up to this year, oldest first; those past
  # the 支払期限 of their 請求書 say so. One button says a sale was paid today; the
  # date and the account can be changed on its form.
  def unreceived_sales
    return if @unreceived.empty?

    div(id: "unreceived-sales", class: "mb-3 rounded-md border border-line px-3 py-2") do
      div(class: "flex items-baseline justify-between gap-3") do
        h3(class: "text-sm font-semibold text-ink") { t(".unreceived.title", count: @unreceived.size) }
        span(class: "text-sm tabular-nums text-muted") { yen(@unreceived.sum(&:received_amount)) }
      end
      ul(class: "max-h-96 overflow-y-auto divide-y divide-line") do
        @unreceived.each do |revenue|
          li(class: "flex flex-wrap items-center gap-2 py-2") do
            span(class: "w-20 shrink-0 tabular-nums text-sm text-muted") { l(revenue.date, format: revenue.date.year == @fiscal_year.year ? :month_day : :year_month) }
            a(href: edit_fiscal_year_revenue_path(revenue.fiscal_year, revenue, return_to: ("dashboard" if revenue.fiscal_year == @fiscal_year)),
              class: "min-w-0 flex-1 basis-32 truncate text-sm #{LINK}") { revenue.client_name }
            if revenue.overdue?
              render Badge.new(text: t(".unreceived.overdue", date: l(revenue.document.due_on, format: :month_day_in_text)), color: :red)
            end
            span(class: "tabular-nums text-sm text-ink") { yen(revenue.received_amount) }
            button_to t(".unreceived.receive"), receive_fiscal_year_revenue_path(revenue.fiscal_year, revenue),
              title: t(".unreceived.receive_title"), class: Button.classes(variant: :secondary, size: :sm)
          end
        end
      end
    end
  end

  def recurring_bill(bill)
    template = bill.recurring_expense
    name = { description: template.description, month: l(bill.month, format: :month_name) } # "電気 5月分", in each sentence's own order
    amount_id = "bill-#{template.id}-#{bill.month.strftime("%Y%m")}-amount"

    li do
      # One form per bill: 登録 records it; スキップ sends the same month to skip
      # (formaction) without needing an amount (formnovalidate).
      form_with(url: record_recurring_expense_path(template), class: "flex flex-wrap items-center gap-2 py-2") do
        input(type: "hidden", name: "month", value: bill.month.iso8601)
        span(class: "w-12 shrink-0 tabular-nums text-sm text-muted") { l(bill.date, format: :month_day) }
        span(class: "min-w-0 flex-1 basis-32 truncate text-sm text-ink") do
          plain template.description
          span(class: "ml-2 text-xs text-muted") { t(".recurring.ratio", ratio: template.business_ratio) } if template.business_ratio < 100
        end
        label(for: amount_id, class: "sr-only") { t(".recurring.amount_label", **name) }
        input(type: "number", id: amount_id, name: "amount", value: template.amount, required: true, min: 1, placeholder: t("common.amount"),
              class: "#{INPUT} w-28 text-right")
        button(type: "submit", class: Button.classes(size: :sm)) { t("common.register") }
        button(type: "submit", formaction: skip_recurring_expense_path(template), formnovalidate: true,
               class: "text-xs text-muted hover:text-ink cursor-pointer", data: { turbo_confirm: t(".recurring.skip_confirm", **name) }) { t(".recurring.skip") }
      end
    end
  end

  def record_all_fixed_bills
    fixed = @recurring_bills.count { |bill| bill.recurring_expense.fixed_amount? }
    return if fixed < 2

    div(class: "pt-1 pb-1 text-right") do
      button_to t(".recurring.record_all", count: fixed), record_all_recurring_expenses_path, params: { fiscal_year_id: @fiscal_year.id },
        class: "text-sm font-medium #{LINK} cursor-pointer"
    end
  end

  def revenue_section
    revenues = @fiscal_year.revenues
    render Card.new do
      section_header(t(".revenue")) do
        render Button.new(href: new_fiscal_year_revenue_path(@fiscal_year, return_to: "dashboard"), variant: :secondary, size: :sm) { t(".add_revenue") }
      end

      if revenues.none? && (previous = previous_year_to_copy_from)
        # In January, December's revenue to copy is in last year's list.
        p(class: "text-sm text-muted py-2") do
          plain t(".copy_from_previous.before")
          a(href: fiscal_year_revenues_path(previous), class: LINK) { t(".copy_from_previous.link", year: previous.year) }
          plain t(".copy_from_previous.after")
        end
      else
        recent_entries(
          id: "recent-revenues", label: :client_name, empty: t(".no_revenues"),
          records: revenues.order(date: :desc, id: :desc).limit(RECENT_REVENUES),
          edit_path: ->(revenue) { edit_fiscal_year_revenue_path(@fiscal_year, revenue, return_to: "dashboard") },
          copy_path: ->(revenue) { copy_revenue_path(revenue) }
        )
      end
      list_link(fiscal_year_revenues_path(@fiscal_year))
    end
  end

  # 売上 − 経費（按分後）: what the business has earned so far, before 消費税（租税公課）and
  # 青色申告特別控除 (the tax summary applies those).
  def business_profit
    profit = @fiscal_year.business_profit
    div(id: "business-profit") do
      h2(class: "text-sm font-medium text-muted") { t(".business_profit.title") }
      p(class: "mt-2 font-display text-4xl font-semibold tabular-nums #{profit.negative? ? "text-negative" : "text-ink"}") do
        plain profit.negative? ? "-#{yen(profit.abs)}" : yen(profit)
      end
      p(class: "mt-2 text-xs text-muted") do
        plain t(".business_profit.formula")
        plain " · #{t(".business_profit.before_blue_deduction")}" if @fiscal_year.blue?
      end
      business_profit_target(profit)
    end
  end

  # Progress towards the year's target as a meter: one ratio against a limit, with the
  # figures printed beside it. The fill stops at 100% and the text carries any surplus.
  def business_profit_target(profit)
    target = @fiscal_year.business_profit_target
    unless target
      p(class: "mt-4 text-sm") { a(href: edit_fiscal_year_path(@fiscal_year), class: LINK) { t(".target.set") } }
      return
    end

    progress = @fiscal_year.business_profit_progress(profit)
    reached = profit >= target
    div(id: "business-profit-target", class: "mt-5") do
      div(class: "flex items-baseline justify-between gap-3 text-sm") do
        span(class: "text-muted") do
          plain t(".target.label")
          whitespace
          span(class: "ml-1 font-semibold tabular-nums text-ink") { yen(target) }
        end
        span(class: "font-semibold tabular-nums text-ink") { "#{progress}%" }
      end
      div(class: "mt-2 h-3 w-full rounded-full bg-primary-soft", role: "meter", aria_label: t(".target.meter"),
          aria_valuemin: 0, aria_valuemax: 100, aria_valuenow: [ progress, 100 ].min, aria_valuetext: "#{progress}%") do
        div(class: "h-3 rounded-full bg-primary", style: "width: #{[ progress, 100 ].min}%") if progress.positive?
      end
      div(class: "mt-2 flex items-baseline justify-between gap-3 text-sm") do
        if reached
          span(class: "font-medium text-positive") { t(".target.reached") }
          span(class: "tabular-nums text-muted") { "+#{yen(profit - target)}" } if profit > target
        else
          span(class: "text-muted") { t(".target.to_go") }
          span(class: "font-semibold tabular-nums text-ink") { yen(target - profit) }
        end
      end
      p(class: "mt-2 text-right text-xs") { a(href: edit_fiscal_year_path(@fiscal_year), class: LINK) { t(".target.change") } }
    end
  end

  # 複製: the new-revenue form filled in from this one, a month later, in that
  # month's fiscal year (none until that year has been started). It opens as an
  # inline row in the frame under the revenue.
  def copy_revenue_path(revenue)
    fiscal_year = revenue.next_month_fiscal_year
    new_fiscal_year_revenue_path(fiscal_year, from_revenue: revenue.id, return_to: "dashboard") if fiscal_year
  end

  def previous_year_to_copy_from
    previous = @fiscal_year.previous_year
    previous if previous&.revenues&.exists?
  end

  def salary_summary
    salary = @fiscal_year.salary_income
    if salary
      summary_card(term(:salary_income), value: yen(salary.salary_income_amount), detail: "#{term(:gross_salary)} #{yen(salary.gross_salary)}",
                   link_text: t(".details"), link_path: fiscal_year_salary_income_path(@fiscal_year))
    else
      summary_card(term(:salary_income), detail: t(".not_entered"), link_text: t(".enter"), link_path: new_fiscal_year_salary_income_path(@fiscal_year))
    end
  end

  def deduction_summary
    deductions = @fiscal_year.deductions
    count = deductions.count
    if count.positive?
      summary_card(term(:income_deductions), value: yen(deductions.sum(:amount)),
                   detail: "#{t(".entries", count: count)} · #{t(".basic_deduction_automatic")}",
                   link_text: t(".list"), link_path: fiscal_year_deductions_path(@fiscal_year))
    else
      summary_card(term(:income_deductions), detail: "#{t(".not_entered")} · #{t(".basic_deduction_automatic")}",
                   link_text: t("common.add"), link_path: new_fiscal_year_deduction_path(@fiscal_year))
    end
  end

  def section_header(title, &actions)
    div(class: "flex items-center justify-between gap-3 mb-4") do
      h2(class: "whitespace-nowrap text-base font-semibold text-ink") { title }
      div(class: "flex items-center gap-2", &actions)
    end
  end

  # Latest entries, each linking to its edit form (which comes back here), plus
  # 複製 where copy_path gives a path for the entry. Its inline row loads into
  # the empty frame under the entry. by_month heads each month's entries with
  # the month and what was spent in it (実額, from the cashflow months).
  def recent_entries(id:, records:, label:, edit_path:, empty:, copy_path: nil, by_month: false)
    if records.empty?
      p(class: "text-sm text-muted py-2") { empty }
      return
    end

    ul(id: id, class: "divide-y divide-line border-t border-line") do
      records.each_with_index do |record, index|
        copy = copy_path&.call(record)
        month_heading(record.date.month) if by_month && record.date.month != (index.zero? ? nil : records[index - 1].date.month)
        li do
          div(class: "flex items-center gap-3") do
            a(href: edit_path.(record), class: "flex min-w-0 flex-1 items-baseline gap-3 py-2 px-2 -mx-2 rounded-md text-sm hover:bg-sunken") do
              span(class: "w-12 shrink-0 tabular-nums text-subtle") { l(record.date, format: :month_day) }
              span(class: "min-w-0 flex-1 truncate text-ink") { record.public_send(label) }
              span(class: "tabular-nums text-ink") { yen(record.amount) }
            end
            if copy
              a(href: copy, title: t(".duplicate_title"), data: { turbo_frame: Views::Revenues::CopyRow.frame_id(record) },
                class: "shrink-0 text-xs #{LINK}") { t(".duplicate") }
            end
          end
          turbo_frame(id: Views::Revenues::CopyRow.frame_id(record), class: "block") if copy
        end
      end
    end
  end

  def month_heading(month)
    li(class: "flex items-baseline justify-between gap-3 bg-sunken px-2 py-1 -mx-2 text-xs text-muted") do
      span(class: "font-semibold text-ink") { l(Date.new(@fiscal_year.year, month), format: :month_name) }
      span(class: "tabular-nums") { t(".month_spent", amount: yen(@months[month - 1].expense)) }
    end
  end

  def list_link(path)
    div(class: "mt-3 text-right") do
      a(href: path, class: "text-sm #{LINK}") { t(".list_link") }
    end
  end

  # The once-a-year sections: one line with the key figure and a single link.
  def summary_card(title, detail:, link_text:, link_path:, value: nil)
    div(class: "bg-surface rounded-lg border border-line px-5 py-4 flex items-center justify-between gap-4") do
      div(class: "min-w-0") do
        p(class: "text-sm font-medium text-muted") { title }
        p(class: "text-lg font-semibold tabular-nums text-ink") { value } if value
        p(class: "text-xs text-muted") { detail }
      end
      a(href: link_path, class: "shrink-0 text-sm #{LINK}") { link_text }
    end
  end
end
