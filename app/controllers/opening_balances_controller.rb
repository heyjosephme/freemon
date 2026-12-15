# frozen_string_literal: true

# 期首残高: the opening amounts of the book's earliest year (OpeningBalances),
# reached from that year's 設定. Any other year's address leads to the
# earliest year's page: later years carry their balances over and have
# nothing to enter.
class OpeningBalancesController < ApplicationController
  before_action :set_fiscal_year
  before_action :lead_to_the_earliest_year

  def show
    render Views::OpeningBalances::Show.new(fiscal_year: @fiscal_year, balances: @balances)
  end

  def update
    typed = @balances.accounts.to_h { |account| [ account.id.to_s, params.dig(:amounts, account.id.to_s) ] }
    if @balances.save(typed)
      redirect_to fiscal_year_opening_balances_path(@fiscal_year), notice: t("flash.opening_balances.saved")
    else
      render Views::OpeningBalances::Show.new(fiscal_year: @fiscal_year, balances: @balances), status: :unprocessable_entity
    end
  end

  private

  def set_fiscal_year
    @fiscal_year = Current.book.fiscal_years.find(params[:fiscal_year_id])
    @balances = OpeningBalances.new(Current.book)
  end

  def lead_to_the_earliest_year
    redirect_to fiscal_year_opening_balances_path(@balances.fiscal_year), status: :see_other unless @balances.fiscal_year == @fiscal_year
  end
end
