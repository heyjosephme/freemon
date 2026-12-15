# frozen_string_literal: true

# 期首残高: what the business had and owed on January 1st of the book's
# earliest year, one amount per balance-sheet account. 元入金 is the
# difference, worked out as the amounts are typed (and again by the server
# when they are saved); it is never typed.
class Views::OpeningBalances::Show < Views::Base
  def initialize(fiscal_year:, balances:)
    @fiscal_year = fiscal_year
    @balances = balances
  end

  def view_template
    render PageHeader.new(title: t(".title", year: @fiscal_year.year, opening_balance: term(:opening_balance)),
                          back_path: edit_fiscal_year_path(@fiscal_year))

    form_with(url: fiscal_year_opening_balances_path(@fiscal_year), method: :patch, class: "max-w-2xl space-y-6",
              data: { controller: "opening-balances" }) do
      render Card.new do
        p(class: "mb-2 text-sm text-muted") { t(".intro", date: l(@balances.date, format: :full)) }
        p(class: "mb-4 text-sm text-muted") { t(".posting", opening_entry: term(:opening_entry)) }
        if @balances.invalid.any?
          p(id: "opening-balances-error", class: "mb-4 text-sm text-negative") { t(".invalid") }
        end

        section(term(:assets), @balances.assets, "asset")
        section(term(:liabilities), @balances.liabilities, "liability")

        div(id: "opening-capital", class: "mt-6 flex items-baseline justify-between gap-4 border-t-2 border-ink pt-3") do
          div do
            p(class: "text-sm font-semibold text-ink") { term(:opening_capital) }
            p(class: "text-xs text-muted") { t(".capital_hint") }
          end
          span(class: "text-lg font-semibold tabular-nums text-ink", data: { opening_balances_target: "capital" }) { yen(@balances.capital) }
        end

        div(class: "flex gap-3 pt-6") do
          button(type: "submit", class: Button.classes) { t("common.save") }
          a(href: balance_sheet_fiscal_year_path(@fiscal_year), class: Button.classes(variant: :secondary)) { term(:balance_sheet) }
        end
      end
    end
  end

  private

  def section(title, accounts, kind)
    h2(class: "mt-4 mb-2 text-sm font-semibold text-ink") { title }
    div(class: "divide-y divide-line border-y border-line") do
      accounts.each do |account|
        id = "amounts_#{account.id}"
        typed = @balances.invalid[account.id]
        amount = @balances.amount_for(account)
        div(class: "flex items-center justify-between gap-4 py-2") do
          label(for: id, class: "min-w-0 flex-1 text-sm text-ink") { account.display_name }
          input(type: "number", id: id, name: "amounts[#{account.id}]", value: typed || (amount if amount.positive?), min: 0, step: 1,
                inputmode: "numeric", placeholder: "¥0", class: "#{INPUT} w-40 text-right #{"ring-negative" if typed}",
                data: { opening_balances_target: kind, action: "input->opening-balances#total" })
        end
      end
    end
  end
end
