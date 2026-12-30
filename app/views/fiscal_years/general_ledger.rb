# frozen_string_literal: true

class Views::FiscalYears::GeneralLedger < Views::Base
  def initialize(fiscal_year:, account:, journal_entries:, accounts:, filter:, identity:, brought_forward: 0, corrected: Set.new)
    @fiscal_year = fiscal_year
    @account = account
    @journal_entries = journal_entries
    @accounts = accounts
    @filter = filter # what the search asked of this account's entries (JournalFilter)
    @identity = identity # whose books, for the printed page
    @brought_forward = brought_forward # 前期繰越, as the 貸借対照表 works it out (BalanceSheetReport)
    @corrected = corrected
  end

  def view_template
    render PrintHeading.new(identity: @identity, filter: @filter)
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: term(:general_ledger)), back_path: fiscal_year_path(@fiscal_year)) do
      a(href: whole_ledger_fiscal_year_path(@fiscal_year), class: "#{LINK} text-sm self-center whitespace-nowrap") { t(".whole") }
      render PrintButton.new
    end

    # Account selector
    div(class: "print:hidden") do
      account_selector
    end

    return unless @account

    # Also for an account with nothing to search while a search is on, carried over from another
    # account: the row is where it is cleared.
    if @journal_entries.any? || @filter.active?
      div(class: "mt-6") do
        render JournalSearch.new(filter: @filter, action: general_ledger_fiscal_year_path(@fiscal_year), keep: { account_id: @account.id })
      end
    end

    div(class: "mt-6") do
      render Card.new(title: t(".account_heading", account: @account.display_name, type: @account.account_type_label)) do
        if @filter.active? && @filter.results.empty?
          p(class: "text-muted text-center py-8") { t(".none_found") }
        # An account that only carries a balance over still has a page: where it started and where it ends.
        elsif @journal_entries.any? || @brought_forward != 0
          render LedgerTable.new(fiscal_year: @fiscal_year, account: @account, entries: @journal_entries, filter: @filter,
                                 brought_forward: @brought_forward, corrected: @corrected)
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

  # A plain GET form that submits when another account is chosen.
  def account_selector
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
  end
end
