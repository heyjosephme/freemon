# frozen_string_literal: true

# A receipt attached to one of the current book's expenses.
class ExpenseReceiptsController < ApplicationController
  include ServesStoredFiles

  def show
    expense = Current.book.fiscal_years.find(params[:fiscal_year_id]).expenses.find(params[:expense_id])
    send_stored_file expense.receipts_attachments.find(params[:id])
  end
end
