# frozen_string_literal: true

class RevenuesController < ApplicationController
  include ReturnsToDashboard
  include ServesStoredFiles

  before_action :set_fiscal_year
  before_action :set_revenue, only: [ :edit, :update, :destroy, :receive ]

  def index
    @revenues = @fiscal_year.revenues.includes(:document, :deposit_account).order(date: :desc)
    render Views::Revenues::Index.new(fiscal_year: @fiscal_year, revenues: @revenues)
  end

  # 複製 (?from_revenue=ID) fills the form from another revenue. Loaded into the
  # frame under that revenue, it's just an inline row; otherwise the full form.
  def new
    source = Current.book.revenues.find_by(id: params[:from_revenue])
    # A sale typed in by hand starts as received (入金済み), into the default bank account.
    @revenue = @fiscal_year.revenues.build(
      source ? copied_attributes(source) : { date: @fiscal_year.default_entry_date, deposit_account: Current.book.default_deposit_account }
    )
    @revenue.marked_received = true
    if source && turbo_frame_request?
      render Views::Revenues::CopyRow.new(fiscal_year: @fiscal_year, revenue: @revenue, source: source, return_to: return_to)
    else
      render Views::Revenues::New.new(fiscal_year: @fiscal_year, revenue: @revenue, back_path: back_path, return_to: return_to)
    end
  end

  def create
    @revenue = @fiscal_year.revenues.build(revenue_params)
    if @revenue.save
      redirect_to back_path, notice: t("flash.revenues.created")
    else
      render Views::Revenues::New.new(fiscal_year: @fiscal_year, revenue: @revenue, back_path: back_path, return_to: return_to),
             status: :unprocessable_entity
    end
  end

  def edit
    render Views::Revenues::Edit.new(fiscal_year: @fiscal_year, revenue: @revenue, back_path: back_path, return_to: return_to)
  end

  def update
    if @revenue.update(revenue_params)
      redirect_to back_path, notice: t("flash.revenues.updated")
    else
      render Views::Revenues::Edit.new(fiscal_year: @fiscal_year, revenue: @revenue, back_path: back_path, return_to: return_to),
             status: :unprocessable_entity
    end
  end

  def destroy
    @revenue.destroy
    redirect_to fiscal_year_revenues_path(@fiscal_year), notice: t("flash.revenues.deleted")
  end

  # 入金済みにする: received today, into the account it names or the book's
  # default. The date and the account can be changed on the edit form.
  def receive
    @revenue.receive! unless @revenue.received?
    redirect_back_or_to back_path, notice: t("flash.revenues.received", name: @revenue.client_name, date: l(@revenue.received_on, format: :month_day_in_text))
  end

  private

  def set_fiscal_year
    @fiscal_year = Current.book.fiscal_years.find(params[:fiscal_year_id])
  end

  def set_revenue
    @revenue = @fiscal_year.revenues.find(params[:id])
  end

  def back_path = dashboard_or(fiscal_year_revenues_path(@fiscal_year))

  # The same client, amount and 源泉徴収, a month after the original. Nothing is saved
  # until the form is submitted.
  def copied_attributes(source)
    { client_name: source.client_name, amount: source.amount, withholding_tax: source.withholding_tax, date: source.next_month_date,
      deposit_account: source.deposit_account || Current.book.default_deposit_account }
  end

  def revenue_params
    params.expect(revenue: [ :client_name, :amount, :withholding_tax, :date, :marked_received, :received_on, :deposit_account_id,
                             invoices: [] ]).then do |permitted|
      # 入金先 is one of this book's accounts, or none.
      if permitted.key?(:deposit_account_id)
        permitted = permitted.except(:deposit_account_id).merge(deposit_account: Current.book.accounts.find_by(id: permitted[:deposit_account_id]))
      end
      next permitted.except(:invoices) if Freemon::Demo.enabled?
      next permitted unless permitted.key?(:invoices)

      permitted.merge(invoices: own_files(permitted[:invoices], @revenue ? @revenue.invoices_attachments : []))
    end
  end
end
