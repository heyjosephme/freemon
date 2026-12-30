# frozen_string_literal: true

class Views::FiscalYears::GeneralLedger < Views::Base
  def initialize(fiscal_year:, account:, journal_entries:, accounts:, filter:, brought_forward: 0, corrected: Set.new)
    @fiscal_year = fiscal_year
    @account = account
    @journal_entries = journal_entries
    @accounts = accounts
    @filter = filter # what the search asked of this account's entries (JournalFilter)
    @brought_forward = brought_forward # 前期繰越, as the 貸借対照表 works it out (BalanceSheetReport)
    @corrected = corrected
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: term(:general_ledger)), back_path: fiscal_year_path(@fiscal_year))

    # Account selector
    render Card.new do
      form(action: general_ledger_fiscal_year_path(@fiscal_year), method: "get", class: "flex gap-3 items-end", data: { controller: "auto-submit" }) do
        # Another account, searched the same way.
        @filter.to_params.each { |name, value| input(type: "hidden", name: name.to_s, value: value) }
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

    if @journal_entries.any?
      div(class: "mt-6") do
        render JournalSearch.new(filter: @filter, action: general_ledger_fiscal_year_path(@fiscal_year), keep: { account_id: @account.id })
      end
    end

    div(class: "mt-6") do
      render Card.new(title: t(".account_heading", account: @account.display_name, type: @account.account_type_label)) do
        # An account that only carries a balance over still has a page: where it started and where it ends.
        if @filter.active? && @filter.results.empty?
          p(class: "text-muted text-center py-8") { t(".none_found") }
        elsif @journal_entries.any? || @brought_forward != 0
          running_balance = @brought_forward
          found_debits = found_credits = 0

          table(class: "min-w-full divide-y divide-line") do
            thead do
              tr do
                th(class: th_classes) { term(:entry_number) }
                th(class: th_classes) { t("common.date") }
                th(class: th_classes) { t(".description") }
                th(class: th_classes) { term(:contra_account) }
                th(class: "#{th_classes} text-right") { term(:debit) }
                th(class: "#{th_classes} text-right") { term(:credit) }
                th(class: "#{th_classes} text-right") { t(".balance") }
              end
            end
            tbody(class: "divide-y divide-line") do
              # Left out when there is nothing to bring forward, as in the book's first year.
              # Not an entry, so a search doesn't find it; the balances under it still start from it.
              if @brought_forward != 0 && !@filter.active?
                tr(id: "brought-forward") do
                  td(class: td_classes) { "" }
                  td(class: "#{td_classes} whitespace-nowrap") { Date.new(@fiscal_year.year, 1, 1).iso8601 }
                  td(class: td_classes, colspan: 4) { term(:brought_forward) }
                  td(class: "#{td_classes} text-right font-medium") { yen(@brought_forward) }
                end
              end

              @journal_entries.each do |je|
                lines_for_account = je.lines.select { |l| l.account_id == @account.id }

                lines_for_account.each_with_index do |line, index|
                  debit_amount = line.debit? ? line.amount : 0
                  credit_amount = line.credit? ? line.amount : 0

                  # For debit-normal accounts (assets, expenses): debits increase, credits decrease
                  # For credit-normal accounts (liabilities, equity, revenue): credits increase, debits decrease
                  if @account.debit_normal?
                    running_balance += debit_amount - credit_amount
                  else
                    running_balance += credit_amount - debit_amount
                  end
                  # A search shows the rows it found, each with the balance it really had.
                  next unless !@filter.active? || (@filter.matches?(je) && @filter.shows?(line))

                  found_debits += debit_amount
                  found_credits += credit_amount

                  tr do
                    td(class: "#{td_classes} align-top") { render EntryNumber.new(entry: je, corrected: @corrected.include?(je.number)) if index.zero? }
                    td(class: "#{td_classes} whitespace-nowrap") { je.date.iso8601 }
                    # What the app wrote for a sale or an expense is Japanese in every language.
                    td(class: td_classes) do
                      span(lang: ("ja" unless je.manual?)) { je.description }
                      if (payee = @filter.payee_of(je))
                        div(class: "text-xs text-muted") { payee }
                      end
                    end
                    td(class: td_classes) { contra(je, line) }
                    td(class: "#{td_classes} text-right") { debit_amount > 0 ? yen(debit_amount) : "" }
                    td(class: "#{td_classes} text-right") { credit_amount > 0 ? yen(credit_amount) : "" }
                    td(class: "#{td_classes} text-right font-medium") { yen(running_balance) }
                  end
                end
              end
            end
            tfoot do
              if @filter.active?
                # What was found, not where the account ends: the rows shown are not all of it.
                tr(class: "bg-sunken", id: "found-totals") do
                  td(class: "#{td_classes} font-bold", colspan: 4) { t(".found_totals") }
                  td(class: "#{td_classes} text-right font-bold") { yen(found_debits) }
                  td(class: "#{td_classes} text-right font-bold") { yen(found_credits) }
                  td(class: td_classes) { "" }
                end
              else
                tr(class: "bg-sunken", id: "closing-balance") do
                  td(class: "#{td_classes} font-bold", colspan: 6) { t(".closing_balance") }
                  td(class: "#{td_classes} text-right font-bold") { yen(running_balance) }
                end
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


  # 相手方勘定科目: the one account on the other side, or 諸口 when there are several.
  def contra(entry, line)
    others = entry.counter_accounts(line)
    others.one? ? others.first.display_name : (term(:sundries) if others.any?)
  end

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
