# frozen_string_literal: true

class Views::Expenses::Edit < Views::Base
  def initialize(fiscal_year:, expense:, back_path:, return_to: nil, list_params: {})
    @fiscal_year = fiscal_year
    @expense = expense
    @back_path = back_path
    @return_to = return_to
    @list_params = list_params
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: @back_path) do
      # Bills like this one can repeat as a 定期経費, copied from here.
      if @expense.ordinary? && @expense.recurring_expense_id.nil?
        render Button.new(href: new_recurring_expense_path(from_expense: @expense.id), variant: :secondary, size: :sm) { t(".make_recurring") }
      end
    end
    render Views::Expenses::Form.new(fiscal_year: @fiscal_year, expense: @expense, back_path: @back_path, return_to: @return_to, list_params: @list_params)
  end
end
