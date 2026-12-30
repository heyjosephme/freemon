# frozen_string_literal: true

class ExpensesController < ApplicationController
  include ReturnsToDashboard
  include ServesStoredFiles

  before_action :set_fiscal_year
  before_action :set_expense, only: [ :edit, :update, :destroy ]

  def index
    filter = ExpenseFilter.new(@fiscal_year.expenses.with_attached_receipts, params, book: Current.book)
    render Views::Expenses::Index.new(fiscal_year: @fiscal_year, filter: filter)
  end

  def new
    @expense = @fiscal_year.expenses.build(date: @fiscal_year.default_entry_date, business_ratio: 100,
                                           payment_account: Current.book.default_payment_account)
    render Views::Expenses::New.new(fiscal_year: @fiscal_year, expense: @expense, back_path: back_path, return_to: return_to)
  end

  def create
    @expense = @fiscal_year.expenses.build(expense_params)
    if @expense.save
      if return_to # the dashboard's next quick-add starts on this day, paid from the same place
        flash[:entry_date] = @expense.date.iso8601
        flash[:payment_account_id] = @expense.payment_account_id.to_s # "" is the plain 普通預金
      end
      redirect_to back_path, notice: t("flash.expenses.created")
    else
      render Views::Expenses::New.new(fiscal_year: @fiscal_year, expense: @expense, back_path: back_path, return_to: return_to),
             status: :unprocessable_entity
    end
  end

  def edit
    render Views::Expenses::Edit.new(fiscal_year: @fiscal_year, expense: @expense, back_path: back_path, return_to: return_to, list_params: list_params)
  end

  def update
    if @expense.update(expense_params)
      redirect_to back_path, notice: t("flash.expenses.updated")
    else
      render Views::Expenses::Edit.new(fiscal_year: @fiscal_year, expense: @expense, back_path: back_path, return_to: return_to, list_params: list_params),
             status: :unprocessable_entity
    end
  end

  def destroy
    @expense.destroy
    redirect_to list_path, notice: t("flash.expenses.deleted")
  end

  private

  def set_fiscal_year
    @fiscal_year = Current.book.fiscal_years.find(params[:fiscal_year_id])
  end

  def set_expense
    @expense = @fiscal_year.expenses.find(params[:id])
  end

  def back_path = dashboard_or(list_path)

  # The list as it was filtered and sorted when the form was opened or the row
  # deleted. Only what ExpenseFilter understands is carried, and the address is
  # built here: nothing redirects to a URL from the params.
  def list_params = ExpenseFilter.new(@fiscal_year.expenses, params, book: Current.book).to_params

  def list_path = fiscal_year_expenses_path(@fiscal_year, list_params)

  def expense_params
    params.expect(expense: [ :description, :payee, :amount, :category, :kind, :accounting_method, :useful_life, :business_ratio,
                             :invoice_eligible, :purchase_channel, :date, :payment_account_id, receipts: [] ]).then do |permitted|
      # 支払元 is one of this book's accounts, or none.
      if permitted.key?(:payment_account_id)
        permitted = permitted.except(:payment_account_id).merge(payment_account: Current.book.accounts.find_by(id: permitted[:payment_account_id]))
      end
      next permitted.except(:receipts) if Freemon::Demo.enabled?
      next permitted unless permitted.key?(:receipts)

      permitted.merge(receipts: own_files(permitted[:receipts], @expense ? @expense.receipts_attachments : []))
    end
  end
end
