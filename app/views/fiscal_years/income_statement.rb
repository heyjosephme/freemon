# frozen_string_literal: true

class Views::FiscalYears::IncomeStatement < Views::Base
  def initialize(fiscal_year:)
    @fiscal_year = fiscal_year
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: term(:income_statement)), back_path: fiscal_year_path(@fiscal_year))

    lines = JournalEntryLine
      .joins(:journal_entry, :account)
      .where(journal_entries: { fiscal_year_id: @fiscal_year.id })

    # Revenue accounts: credit-normal, so sum credits - debits
    revenue_accounts = @fiscal_year.book.accounts.by_type(:revenue)
    revenue_totals = account_balances(lines, revenue_accounts, credit_normal: true)
    total_revenue = revenue_totals.values.sum

    # Expense accounts: debit-normal, so sum debits - credits
    expense_accounts = @fiscal_year.book.accounts.by_type(:expense)
    expense_totals = account_balances(lines, expense_accounts, credit_normal: false)
    total_expenses = expense_totals.values.sum

    net_income = total_revenue - total_expenses

    render Card.new do
      # Revenue section
      h3(class: "text-sm font-semibold text-muted mb-3") { t(".revenue_section") }
      revenue_totals.each do |account, amount|
        next if amount == 0
        render SummaryRow.new(label: account.display_name, indent: true) do
          render MoneyDisplay.new(amount: amount)
        end
      end
      render SummaryRow.new(label: t(".total_revenue"), highlight: true) do
        render MoneyDisplay.new(amount: total_revenue)
      end

      hr(class: "my-4")

      # Expense section
      h3(class: "text-sm font-semibold text-muted mb-3") { t(".expense_section") }
      expense_totals.each do |account, amount|
        next if amount == 0
        render SummaryRow.new(label: account.display_name, indent: true) do
          render MoneyDisplay.new(amount: amount)
        end
      end
      render SummaryRow.new(label: t(".total_expenses"), highlight: true) do
        render MoneyDisplay.new(amount: total_expenses)
      end

      hr(class: "my-6")

      # Net income
      div(class: "text-center py-4") do
        h3(class: "text-lg font-semibold text-ink") { term(:net_income) }
        p(class: "font-display font-semibold tabular-nums text-3xl mt-2 #{net_income >= 0 ? 'text-positive' : 'text-negative'}") do
          plain yen(net_income)
        end
      end
    end
  end

  private

  def account_balances(lines, accounts, credit_normal:)
    result = {}
    accounts.each do |account|
      account_lines = lines.where(account_id: account.id)
      debit_total = account_lines.where(side: :debit).sum(:amount)
      credit_total = account_lines.where(side: :credit).sum(:amount)
      balance = credit_normal ? (credit_total - debit_total) : (debit_total - credit_total)
      result[account] = balance
    end
    result
  end
end
