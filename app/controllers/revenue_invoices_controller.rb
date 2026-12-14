# frozen_string_literal: true

# An invoice attached to one of the current book's revenues.
class RevenueInvoicesController < ApplicationController
  include ServesStoredFiles

  def show
    revenue = Current.book.fiscal_years.find(params[:fiscal_year_id]).revenues.find(params[:revenue_id])
    send_stored_file revenue.invoices_attachments.find(params[:id])
  end
end
