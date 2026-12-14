# frozen_string_literal: true

class ExpensesController < ApplicationController
  include ReturnsToDashboard
  include ServesStoredFiles

  before_action :set_fiscal_year
  before_action :set_expense, only: [ :edit, :update, :destroy ]

  def index
    @expenses = @fiscal_year.expenses.with_attached_receipts.order(date: :desc)
    render Views::Expenses::Index.new(fiscal_year: @fiscal_year, expenses: @expenses)
  end

  def new
    @expense = @fiscal_year.expenses.build(date: @fiscal_year.default_entry_date, business_ratio: 100)
    render Views::Expenses::New.new(fiscal_year: @fiscal_year, expense: @expense, back_path: back_path, return_to: return_to)
  end

  def create
    @expense = @fiscal_year.expenses.build(expense_params)
    if @expense.save
      flash[:entry_date] = @expense.date.iso8601 if return_to # the dashboard's next quick-add starts on this day
      redirect_to back_path, notice: t("flash.expenses.created")
    else
      render Views::Expenses::New.new(fiscal_year: @fiscal_year, expense: @expense, back_path: back_path, return_to: return_to),
             status: :unprocessable_entity
    end
  end

  def edit
    render Views::Expenses::Edit.new(fiscal_year: @fiscal_year, expense: @expense, back_path: back_path, return_to: return_to)
  end

  def update
    if @expense.update(expense_params)
      redirect_to back_path, notice: t("flash.expenses.updated")
    else
      render Views::Expenses::Edit.new(fiscal_year: @fiscal_year, expense: @expense, back_path: back_path, return_to: return_to),
             status: :unprocessable_entity
    end
  end

  def destroy
    @expense.destroy
    redirect_to fiscal_year_expenses_path(@fiscal_year), notice: t("flash.expenses.deleted")
  end

  private

  def set_fiscal_year
    @fiscal_year = Current.book.fiscal_years.find(params[:fiscal_year_id])
  end

  def set_expense
    @expense = @fiscal_year.expenses.find(params[:id])
  end

  def back_path = dashboard_or(fiscal_year_expenses_path(@fiscal_year))

  def expense_params
    params.expect(expense: [ :description, :amount, :category, :kind, :accounting_method, :useful_life, :business_ratio,
                             :invoice_eligible, :purchase_channel, :date, receipts: [] ]).then do |permitted|
      next permitted.except(:receipts) if Freemon::Demo.enabled?
      next permitted unless permitted.key?(:receipts)

      permitted.merge(receipts: own_files(permitted[:receipts], @expense ? @expense.receipts_attachments : []))
    end
  end
end
