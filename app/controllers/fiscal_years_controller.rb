# frozen_string_literal: true

class FiscalYearsController < ApplicationController
  before_action :set_fiscal_year, only: [ :show, :edit, :update, :destroy, :tax_summary, :journal, :general_ledger, :whole_ledger, :income_statement, :balance_sheet, :depreciation, :fixed_asset_tax, :cashflow, :tax_reserve, :tax_saving ]

  def index
    @fiscal_years = fiscal_years.order(year: :desc)
    render Views::FiscalYears::Index.new(fiscal_years: @fiscal_years)
  end

  def current
    fiscal_year = fiscal_years.home
    redirect_to fiscal_year ? fiscal_year_path(fiscal_year) : new_fiscal_year_path
  end

  def show
    render Views::FiscalYears::Show.new(
      fiscal_year: @fiscal_year,
      reserve: TaxReserveEstimator.new(@fiscal_year).calculate,
      months: CashflowReport.new(@fiscal_year).months,
      filing_year: open_filing_year,
      start_current_year: start_current_year?,
      recurring_bills: Current.book.recurring_expenses.pending_in(@fiscal_year.year),
      entry_date: entry_date,
      payment_account: remembered_payment_account,
      unreceived: Current.book.revenues.unreceived.where(date: ..Date.new(@fiscal_year.year, 12, 31)).includes(:document, :fiscal_year).to_a,
      received_notice: Current.book.received_notice?
    )
  end

  # A new year starts with the latest year's settings (FiscalYear#settings_for), so the
  # dashboard's one-button start needs to send nothing but the year.
  def new
    year = fiscal_years.suggested_new_year
    @fiscal_year = fiscal_years.new(copied_settings(year).merge(year:))
    render Views::FiscalYears::New.new(fiscal_year: @fiscal_year)
  end

  def create
    attributes = fiscal_year_params
    @fiscal_year = fiscal_years.new(copied_settings(attributes[:year].to_i).merge(attributes.to_h.symbolize_keys))
    if @fiscal_year.save
      # An earlier year than any before now holds the opening balances, which were typed in for another January 1st.
      flash[:alert] = t("flash.fiscal_years.opening_balances_moved", year: @fiscal_year.year) if @fiscal_year.took_opening_balances
      redirect_to @fiscal_year, notice: t("flash.fiscal_years.created")
    else
      render Views::FiscalYears::New.new(fiscal_year: @fiscal_year), status: :unprocessable_entity
    end
  end

  def edit
    render Views::FiscalYears::Edit.new(fiscal_year: @fiscal_year)
  end

  def update
    if @fiscal_year.update(fiscal_year_params)
      redirect_to @fiscal_year, notice: t("flash.fiscal_years.updated")
    else
      render Views::FiscalYears::Edit.new(fiscal_year: @fiscal_year), status: :unprocessable_entity
    end
  end

  def destroy
    if @fiscal_year.destroy
      redirect_to fiscal_years_path, notice: t("flash.fiscal_years.destroyed")
    else
      redirect_to fiscal_years_path, status: :see_other, alert: @fiscal_year.errors.full_messages.to_sentence
    end
  end

  # The 仕訳帳 had a second page here; its address leads to the one there is.
  def journal
    redirect_to fiscal_year_journal_entries_path(@fiscal_year), status: :moved_permanently
  end

  def general_ledger
    accounts = Current.book.accounts.ordered
    @account = params[:account_id].present? ? accounts.find(params[:account_id]) : accounts.first
    entries = @fiscal_year.journal_entries
      .joins(:lines).where(journal_entry_lines: { account_id: @account&.id })
      .includes(lines: :account).distinct.chronological.to_a
    @books_print = true # a landscape sheet (the layout)
    render Views::FiscalYears::GeneralLedger.new(
      fiscal_year: @fiscal_year, account: @account, journal_entries: entries, accounts: accounts,
      filter: JournalFilter.new(entries, params, payees: JournalFilter.payees(Current.book, entries), account: @account),
      identity: print_identity,
      # 前期繰越, from the figures the 貸借対照表 is made of.
      brought_forward: (@account ? BalanceSheetReport.new(@fiscal_year).opening_balance(@account) : 0),
      corrected: Current.book.ledger_versions.corrected(entries.map(&:number))
    )
  end

  # The whole 総勘定元帳, an account after another, to print: those with an entry in the year or a
  # balance brought forward. One load of the year's entries; the balances are the 貸借対照表's.
  def whole_ledger
    entries = @fiscal_year.journal_entries.includes(lines: :account).chronological.to_a
    report = BalanceSheetReport.new(@fiscal_year)
    by_account = entries.each_with_object(Hash.new { |hash, id| hash[id] = [] }) do |entry, found|
      entry.lines.map(&:account_id).uniq.each { |id| found[id] << entry }
    end
    pages = Current.book.accounts.ordered.filter_map do |account|
      brought_forward = report.opening_balance(account)
      [ account, by_account[account.id], brought_forward ] if by_account.key?(account.id) || brought_forward != 0
    end
    @books_print = true
    render Views::FiscalYears::WholeLedger.new(
      fiscal_year: @fiscal_year, pages: pages, payees: JournalFilter.payees(Current.book, entries),
      corrected: Current.book.ledger_versions.corrected(entries.map(&:number)), identity: print_identity
    )
  end

  def income_statement
    render Views::FiscalYears::IncomeStatement.new(fiscal_year: @fiscal_year)
  end

  def balance_sheet
    render Views::FiscalYears::BalanceSheet.new(fiscal_year: @fiscal_year)
  end

  def depreciation
    render Views::FiscalYears::Depreciation.new(fiscal_year: @fiscal_year, assets: @fiscal_year.depreciation_table_assets)
  end

  def fixed_asset_tax
    render Views::FiscalYears::FixedAssetTax.new(fiscal_year: @fiscal_year, estimate: FixedAssetTaxEstimator.new(@fiscal_year).calculate)
  end

  def tax_summary
    income_tax = IncomeTaxCalculator.new(@fiscal_year).calculate
    consumption_tax = ConsumptionTaxCalculator.new(@fiscal_year).calculate
    render Views::FiscalYears::TaxSummary.new(
      fiscal_year: @fiscal_year,
      income_tax: income_tax,
      consumption_tax: consumption_tax
    )
  end

  def cashflow
    render Views::FiscalYears::Cashflow.new(
      fiscal_year: @fiscal_year,
      report: CashflowReport.new(@fiscal_year)
    )
  end

  def tax_reserve
    render Views::FiscalYears::TaxReserve.new(
      fiscal_year: @fiscal_year,
      reserve: TaxReserveEstimator.new(@fiscal_year).calculate
    )
  end

  def tax_saving
    render Views::FiscalYears::TaxSaving.new(
      fiscal_year: @fiscal_year,
      simulation: TaxSavingSimulator.new(@fiscal_year).calculate
    )
  end

  private

  # Last year's return while its 確定申告 is open (January–March), for its own
  # dashboard and this year's.
  def open_filing_year
    filing_year = fiscal_years.find_by(year: FiscalYear.current_year - 1)
    return unless filing_year&.open_filing_deadlines&.any?

    filing_year if @fiscal_year.year.in?([ filing_year.year, filing_year.year + 1 ])
  end

  # Left by an expense just added from the dashboard, so the quick-add row keeps its date.
  def entry_date
    Date.iso8601(flash[:entry_date].to_s)
  rescue Date::Error
    nil
  end

  # 支払元 of the expense just added from the dashboard, else where a new expense starts.
  def remembered_payment_account
    remembered = flash[:payment_account_id]
    remembered.nil? ? Current.book.default_payment_account : Current.book.accounts.find_by(id: remembered)
  end

  # Until this year has a record, the dashboard the home page lands on offers to create it.
  def start_current_year?
    !fiscal_years.exists?(year: FiscalYear.current_year) && @fiscal_year == fiscal_years.home
  end

  def copied_settings(year) = fiscal_years.latest&.settings_for(year) || {}

  # The current book's years: another book's id is a 404.
  def fiscal_years = Current.book.fiscal_years

  def set_fiscal_year
    @fiscal_year = fiscal_years.find(params[:id])
  end

  def fiscal_year_params
    params.expect(fiscal_year: [ :year, :blue_return, :bookkeeping, :submission, :business_profit_target,
                                 :consumption_tax_method, :simplified_business_class, :consumption_tax_timing ])
  end
end
