# frozen_string_literal: true

class FiscalYearsController < ApplicationController
  before_action :set_fiscal_year, only: [ :show, :edit, :update, :destroy, :tax_summary, :journal, :general_ledger, :income_statement, :balance_sheet, :depreciation, :fixed_asset_tax, :cashflow, :tax_reserve, :tax_saving ]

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
      entry_date: entry_date
    )
  end

  def new
    latest = fiscal_years.latest
    @fiscal_year = fiscal_years.new(year: fiscal_years.suggested_new_year, filing_type: latest&.filing_type || :blue_65,
                                  consumption_tax_timing: latest&.consumption_tax_timing || :accrued)
    render Views::FiscalYears::New.new(fiscal_year: @fiscal_year)
  end

  def create
    @fiscal_year = fiscal_years.new(fiscal_year_params)
    if @fiscal_year.save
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
    @fiscal_year.destroy
    redirect_to fiscal_years_path, notice: t("flash.fiscal_years.destroyed")
  end

  def journal
    entries = @fiscal_year.journal_entries.includes(lines: :account).chronological
    render Views::FiscalYears::Journal.new(fiscal_year: @fiscal_year, journal_entries: entries)
  end

  def general_ledger
    accounts = Current.book.accounts.ordered
    @account = params[:account_id].present? ? accounts.find(params[:account_id]) : accounts.first
    entries = @fiscal_year.journal_entries
      .joins(:lines).where(journal_entry_lines: { account_id: @account&.id })
      .includes(lines: :account).distinct.chronological
    render Views::FiscalYears::GeneralLedger.new(
      fiscal_year: @fiscal_year, account: @account, journal_entries: entries, accounts: accounts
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

  # Until this year has a record, the dashboard the home page lands on offers to create it.
  def start_current_year?
    !fiscal_years.exists?(year: FiscalYear.current_year) && @fiscal_year == fiscal_years.home
  end

  # The current book's years: another book's id is a 404.
  def fiscal_years = Current.book.fiscal_years

  def set_fiscal_year
    @fiscal_year = fiscal_years.find(params[:id])
  end

  def fiscal_year_params
    params.expect(fiscal_year: [ :year, :filing_type, :business_profit_target, :consumption_tax_timing ])
  end
end
