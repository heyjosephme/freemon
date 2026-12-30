# frozen_string_literal: true

# The whole 総勘定元帳 of a year on one page, for printing: every account that
# has an entry or a balance brought forward, in the order of their codes, each
# starting a new sheet of paper. The same tables as the account's own page.
class Views::FiscalYears::WholeLedger < Views::Base
  # `pages` are [account, its entries, 前期繰越] in order.
  def initialize(fiscal_year:, pages:, payees:, corrected:, identity:)
    @fiscal_year = fiscal_year
    @pages = pages
    @payees = payees
    @corrected = corrected
    @identity = identity
  end

  def view_template
    render PrintHeading.new(identity: @identity)
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: term(:general_ledger)), back_path: general_ledger_fiscal_year_path(@fiscal_year)) do
      render PrintButton.new
    end

    return render(EmptyState.new(message: t(".empty"))) if @pages.empty?

    p(class: "mb-6 text-sm text-muted print:hidden") { t(".hint") }

    @pages.each_with_index do |(account, entries, brought_forward), index|
      section(class: "ledger-account mb-6 #{"print:break-before-page" unless index.zero?}") do
        render Card.new(title: t("views.fiscal_years.general_ledger.account_heading", account: account.display_name, type: account.account_type_label)) do
          render LedgerTable.new(fiscal_year: @fiscal_year, account: account, entries: entries, brought_forward: brought_forward, corrected: @corrected,
                                 filter: JournalFilter.new(entries, {}, payees: @payees, account: account))
        end
      end
    end
  end
end
