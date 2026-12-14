# frozen_string_literal: true

class Views::FiscalYears::GeneralLedger < Views::Base
  def initialize(fiscal_year:, account:, journal_entries:, accounts:)
    @fiscal_year = fiscal_year
    @account = account
    @journal_entries = journal_entries
    @accounts = accounts
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: term(:general_ledger)), back_path: fiscal_year_path(@fiscal_year))

    # Account selector
    render Card.new do
      form(action: general_ledger_fiscal_year_path(@fiscal_year), method: "get", class: "flex gap-3 items-end", data: { controller: "auto-submit" }) do
        div(class: "flex-1") do
          label(for: "account_id", class: LABEL) { term(:account_title) }
          select(name: "account_id", id: "account_id", class: input_classes, data: { action: "change->auto-submit#submit" }) do
            @accounts.each do |acc|
              if acc.id == @account&.id
                option(value: acc.id, selected: true) { acc.display_name }
              else
                option(value: acc.id) { acc.display_name }
              end
            end
          end
        end
      end
    end

    return unless @account

    div(class: "mt-6") do
      render Card.new(title: t(".account_heading", account: @account.display_name, type: @account.account_type_label)) do
        if @journal_entries.any?
          running_balance = 0

          table(class: "min-w-full divide-y divide-line") do
            thead do
              tr do
                th(class: th_classes) { t("common.date") }
                th(class: th_classes) { t(".description") }
                th(class: "#{th_classes} text-right") { term(:debit) }
                th(class: "#{th_classes} text-right") { term(:credit) }
                th(class: "#{th_classes} text-right") { t(".balance") }
              end
            end
            tbody(class: "divide-y divide-line") do
              @journal_entries.each do |je|
                lines_for_account = je.lines.select { |l| l.account_id == @account.id }

                lines_for_account.each do |line|
                  debit_amount = line.debit? ? line.amount : 0
                  credit_amount = line.credit? ? line.amount : 0

                  # For debit-normal accounts (assets, expenses): debits increase, credits decrease
                  # For credit-normal accounts (liabilities, equity, revenue): credits increase, debits decrease
                  if @account.debit_normal?
                    running_balance += debit_amount - credit_amount
                  else
                    running_balance += credit_amount - debit_amount
                  end

                  tr do
                    td(class: "#{td_classes} whitespace-nowrap") { je.date.to_s }
                    # What the app wrote for a sale or an expense is Japanese in every language.
                    td(class: td_classes, lang: ("ja" unless je.manual?)) { je.description }
                    td(class: "#{td_classes} text-right") { debit_amount > 0 ? yen(debit_amount) : "" }
                    td(class: "#{td_classes} text-right") { credit_amount > 0 ? yen(credit_amount) : "" }
                    td(class: "#{td_classes} text-right font-medium") { yen(running_balance) }
                  end
                end
              end
            end
            tfoot do
              tr(class: "bg-sunken") do
                td(class: "#{td_classes} font-bold", colspan: 4) { t(".closing_balance") }
                td(class: "#{td_classes} text-right font-bold") { yen(running_balance) }
              end
            end
          end
        else
          p(class: "text-muted text-center py-8") { t(".empty") }
        end
      end
    end
  end

  private


  def input_classes
    "block w-full #{INPUT}"
  end

  def th_classes
    "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  end

  def td_classes
    "px-4 py-3 text-sm tabular-nums text-ink"
  end
end
