# frozen_string_literal: true

# One account's page of the 総勘定元帳: 前期繰越, its entries with 伝票番号,
# 相手方勘定科目 and the running balance, and 期末残高 (or, searched, the
# totals of the rows found). The 総勘定元帳 shows one; the page that shows the
# whole ledger for printing shows one per account.
class Components::LedgerTable < Components::Base
  def initialize(fiscal_year:, account:, entries:, filter:, brought_forward: 0, corrected: Set.new)
    @fiscal_year = fiscal_year
    @account = account
    @entries = entries                 # the year's entries that have a line on the account, in order
    @filter = filter                   # what the search asked of them (JournalFilter)
    @brought_forward = brought_forward # 前期繰越, as the 貸借対照表 works it out (BalanceSheetReport)
    @corrected = corrected
  end

  def view_template
    running_balance = @brought_forward
    found_debits = found_credits = 0

    table(class: "min-w-full divide-y divide-line") do
      thead do
        tr do
          th(class: th_classes) { term(:entry_number) }
          th(class: th_classes) { t("common.date") }
          th(class: th_classes) { text(:description) }
          th(class: th_classes) { term(:contra_account) }
          th(class: "#{th_classes} text-right") { term(:debit) }
          th(class: "#{th_classes} text-right") { term(:credit) }
          th(class: "#{th_classes} text-right") { text(:balance) }
        end
      end
      tbody(class: "divide-y divide-line") do
        # Left out when there is nothing to bring forward, as in the book's first year. Not an entry,
        # so a search doesn't find it; the balances under it still start from it.
        if @brought_forward != 0 && !@filter.active?
          tr(class: "brought-forward break-inside-avoid") do
            td(class: td_classes) { "" }
            td(class: "#{td_classes} whitespace-nowrap") { Date.new(@fiscal_year.year, 1, 1).iso8601 }
            td(class: td_classes, colspan: 4) { term(:brought_forward) }
            td(class: "#{td_classes} text-right font-medium") { yen(@brought_forward) }
          end
        end

        @entries.each do |entry|
          numbered = false # the 伝票番号 goes on the entry's first row that is shown, which a search may make a later line
          entry.lines.select { |line| line.account_id == @account.id }.each do |line|
            debit_amount = line.debit? ? line.amount : 0
            credit_amount = line.credit? ? line.amount : 0
            # Debits add to an asset or an expense; credits to a liability, equity or revenue.
            running_balance += @account.debit_normal? ? debit_amount - credit_amount : credit_amount - debit_amount
            # A search shows the rows it found, each with the balance it really had.
            next unless !@filter.active? || (@filter.matches?(entry) && @filter.shows?(line))

            found_debits += debit_amount
            found_credits += credit_amount

            tr(class: "break-inside-avoid") do
              td(class: "#{td_classes} align-top") { render EntryNumber.new(entry: entry, corrected: @corrected.include?(entry.number)) unless numbered }
              numbered = true
              td(class: "#{td_classes} whitespace-nowrap") { entry.date.iso8601 }
              td(class: td_classes) do
                # What the app wrote for a sale or an expense is Japanese in every language.
                span(lang: ("ja" unless entry.manual?)) { entry.description }
                if (payee = @filter.payee_of(entry))
                  div(class: "text-xs text-muted") { payee }
                end
              end
              td(class: "#{td_classes} min-w-32") { contra(entry, line) }
              td(class: "#{td_classes} text-right whitespace-nowrap") { debit_amount > 0 ? yen(debit_amount) : "" }
              td(class: "#{td_classes} text-right whitespace-nowrap") { credit_amount > 0 ? yen(credit_amount) : "" }
              td(class: "#{td_classes} text-right font-medium whitespace-nowrap") { yen(running_balance) }
            end
          end
        end
      end
      tfoot(class: "table-row-group") do # a footer group would be repeated on every printed page; this is the end of the account
        if @filter.active?
          # What was found, not where the account ends: the rows shown are not all of it.
          tr(class: "found-totals bg-sunken break-inside-avoid") do
            td(class: "#{td_classes} font-bold", colspan: 4) { text(:found_totals) }
            td(class: "#{td_classes} text-right font-bold") { yen(found_debits) }
            td(class: "#{td_classes} text-right font-bold") { yen(found_credits) }
            td(class: td_classes) { "" }
          end
        else
          tr(class: "closing-balance bg-sunken break-inside-avoid") do
            td(class: "#{td_classes} font-bold", colspan: 6) { text(:closing_balance) }
            td(class: "#{td_classes} text-right font-bold") { yen(running_balance) }
          end
        end
      end
    end
  end

  private

  # The 総勘定元帳's own words, under its page's keys.
  def text(key) = t("views.fiscal_years.general_ledger.#{key}")

  # 相手方勘定科目: the one account on the other side, or 諸口 when there are several.
  def contra(entry, line)
    others = entry.counter_accounts(line)
    others.one? ? others.first.display_name : (term(:sundries) if others.any?)
  end

  def th_classes = "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider print:px-2 print:py-1"

  def td_classes = "px-4 py-3 text-sm tabular-nums text-ink print:px-2 print:py-1"
end
