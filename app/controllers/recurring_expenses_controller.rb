# frozen_string_literal: true

class RecurringExpensesController < ApplicationController
  before_action :set_recurring_expense, only: [ :edit, :update, :destroy, :record, :skip ]
  before_action :set_month, only: [ :record, :skip ]

  def index
    render Views::RecurringExpenses::Index.new(recurring_expenses: recurring_expenses.order(:id))
  end

  # From scratch, or 定期経費にする from an existing expense (?from_expense=ID).
  def new
    expense = Current.book.expenses.find_by(id: params[:from_expense])
    @recurring_expense = expense ? RecurringExpense.from_expense(expense) : recurring_expenses.new(starts_on: Date.current)
    render Views::RecurringExpenses::New.new(recurring_expense: @recurring_expense)
  end

  def create
    @recurring_expense = recurring_expenses.new(recurring_expense_params)
    if @recurring_expense.save
      redirect_to recurring_expenses_path, notice: t("flash.recurring_expenses.created")
    else
      render Views::RecurringExpenses::New.new(recurring_expense: @recurring_expense), status: :unprocessable_entity
    end
  end

  def edit
    render Views::RecurringExpenses::Edit.new(recurring_expense: @recurring_expense)
  end

  def update
    if @recurring_expense.update(recurring_expense_params)
      redirect_to recurring_expenses_path, notice: t("flash.recurring_expenses.updated")
    else
      render Views::RecurringExpenses::Edit.new(recurring_expense: @recurring_expense), status: :unprocessable_entity
    end
  end

  def destroy
    @recurring_expense.destroy
    redirect_to recurring_expenses_path, notice: t("flash.recurring_expenses.deleted")
  end

  # 登録: saves one month's bill as an expense and goes back to that year's dashboard.
  def record
    expense = @recurring_expense.expense_for(@month, amount: params[:amount].presence || @recurring_expense.amount)
    return redirect_to(recurring_expenses_path, alert: t("flash.recurring_expenses.not_due", bill: bill_name)) unless expense

    if expense.save
      redirect_to fiscal_year_path(expense.fiscal_year), notice: t("flash.recurring_expenses.recorded", bill: bill_name)
    else
      redirect_to fiscal_year_path(expense.fiscal_year), alert: t("flash.recurring_expenses.not_recorded", bill: bill_name, problems: problems(expense))
    end
  end

  # スキップ: a month without a bill leaves the dashboard; editing the template brings it back.
  def skip
    fiscal_year = Current.book.fiscal_years.find_by!(year: @month.year)
    return redirect_to(recurring_expenses_path, alert: t("flash.recurring_expenses.not_due", bill: bill_name)) unless @recurring_expense.date_in(@month)

    @recurring_expense.skip!(@month)
    redirect_to fiscal_year_path(fiscal_year), notice: t("flash.recurring_expenses.skipped", bill: bill_name)
  end

  # まとめて登録: every fixed-amount bill still open on the year's dashboard.
  def record_all
    fiscal_year = Current.book.fiscal_years.find(params.expect(:fiscal_year_id))
    bills = recurring_expenses.pending_in(fiscal_year.year).select { |bill| bill.recurring_expense.fixed_amount? }
    Expense.transaction { bills.each { |bill| bill.recurring_expense.expense_for(bill.month).save! } }
    redirect_to fiscal_year_path(fiscal_year), notice: t("flash.recurring_expenses.recorded_all", count: bills.size)
  rescue ActiveRecord::RecordInvalid => e
    redirect_to fiscal_year_path(fiscal_year), alert: t("flash.recurring_expenses.none_recorded", name: e.record.description, problems: problems(e.record))
  end

  private

  def recurring_expenses = Current.book.recurring_expenses

  def set_recurring_expense
    @recurring_expense = recurring_expenses.find(params[:id])
  end

  def set_month
    @month = Date.iso8601(params.expect(:month)).beginning_of_month
  rescue Date::Error
    head :bad_request
  end

  # Only ever shown in a message: the expense itself is saved with the template's description.
  def bill_name = t("flash.recurring_expenses.bill", name: @recurring_expense.description, month: l(@month, format: :month_name))

  # Expense's own messages for amount are written to stand under the field, and don't name it.
  def problems(expense)
    return t("flash.recurring_expenses.amount_needed") if expense.errors.include?(:amount)

    expense.errors.map(&:message).join(t("flash.recurring_expenses.problem_separator"))
  end

  def recurring_expense_params
    permitted = params.expect(recurring_expense: [ :description, :payee, :amount, :category, :business_ratio, :invoice_eligible, :purchase_channel,
                                                   :payment_account_id, :interval_months, :starts_on, :ends_on, skipped_months: [] ])
    return permitted unless permitted.key?(:payment_account_id)

    # 支払元 is one of this book's accounts, or none (the book's default when a bill is recorded).
    permitted.except(:payment_account_id).merge(payment_account: Current.book.accounts.find_by(id: permitted[:payment_account_id]))
  end
end
