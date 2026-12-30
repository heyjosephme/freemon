# frozen_string_literal: true

# The 貸借対照表: balances at the end of the year, as BalanceSheetReport works
# them out (the 総勘定元帳 opens and closes each account from the same figures).
class Views::FiscalYears::BalanceSheet < Views::Base
  def initialize(fiscal_year:)
    @fiscal_year = fiscal_year
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: term(:balance_sheet)), back_path: fiscal_year_path(@fiscal_year))

    report = BalanceSheetReport.new(@fiscal_year)
    asset_totals, liability_totals, equity_totals = report.asset_totals, report.liability_totals, report.equity_totals
    opening_capital, net_income = report.opening_capital, report.net_income
    total_assets, total_liabilities, total_liabilities_and_equity = report.total_assets, report.total_liabilities, report.total_liabilities_and_equity

    div(class: "grid grid-cols-1 md:grid-cols-2 gap-6") do
      # Left: Assets
      render Card.new(title: t(".assets_section")) do
        account_rows(asset_totals)
        render SummaryRow.new(label: t(".total_assets"), highlight: true) do
          render MoneyDisplay.new(amount: total_assets, size: :lg)
        end
      end

      # Right: Liabilities + Equity
      render Card.new(title: t(".liabilities_and_equity_section")) do
        h4(class: "text-xs font-semibold text-muted mb-2") { term(:liabilities) }
        account_rows(liability_totals)
        render SummaryRow.new(label: t(".total_liabilities")) do
          render MoneyDisplay.new(amount: total_liabilities)
        end

        hr(class: "my-3")

        h4(class: "text-xs font-semibold text-muted mb-2") { term(:equity) }
        account_rows(equity_totals)
        render SummaryRow.new(label: t(".opening_capital"), indent: true) do
          render MoneyDisplay.new(amount: opening_capital)
        end
        render SummaryRow.new(label: term(:net_income), indent: true) do
          render MoneyDisplay.new(amount: net_income)
        end

        render SummaryRow.new(label: t(".total_liabilities_and_equity"), highlight: true) do
          render MoneyDisplay.new(amount: total_liabilities_and_equity, size: :lg)
        end
      end
    end

    # Balance check
    balanced = report.balanced?
    div(class: "mt-6") do
      render Card.new do
        div(class: "text-center py-2") do
          if balanced
            p(class: "text-positive font-medium") { t(".balanced") }
          else
            p(class: "text-negative font-medium") do
              plain t(".unbalanced", assets: yen(total_assets), liabilities_and_equity: yen(total_liabilities_and_equity))
            end
            p(class: "text-sm text-muted mt-1") { t(".difference", amount: yen(total_assets - total_liabilities_and_equity)) }
          end
        end
      end
    end
  end

  private

  def account_rows(totals)
    totals.each do |account, amount|
      next if amount == 0
      render SummaryRow.new(label: account.display_name, indent: true) do
        render MoneyDisplay.new(amount: amount)
      end
    end
  end
end
