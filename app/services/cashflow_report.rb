# frozen_string_literal: true

# Aggregates a fiscal year's revenues and expenses into a cashflow view:
# monthly in/out with a running balance, plus revenue-by-client and
# expense-by-category breakdowns.
#
# Uses the FULL transaction amount (actual cash moved), deliberately distinct
# from the tax-deductible (家事按分後) figures used by the tax calculators. For
# a sale that is what the client paid: the amount less any 源泉徴収税額, in the
# month it was received (received_on), whichever year the sale itself belongs
# to. A sale that hasn't been received isn't cash yet and isn't counted.
class CashflowReport
  Month = Data.define(:month, :revenue, :expense, :net, :cumulative)
  Slice = Data.define(:label, :amount, :pct)

  attr_reader :fiscal_year

  def initialize(fiscal_year)
    @fiscal_year = fiscal_year
  end

  def months
    @months ||= begin
      revenue_by_month = receipts.each_with_object(Hash.new(0)) { |r, h| h[r.received_on.month] += r.received_amount }
      expense_by_month = fiscal_year.expenses.each_with_object(Hash.new(0)) { |e, h| h[e.date.month] += e.amount }
      cumulative = 0
      (1..12).map do |m|
        revenue = revenue_by_month[m]
        expense = expense_by_month[m]
        net = revenue - expense
        cumulative += net
        Month.new(month: m, revenue: revenue, expense: expense, net: net, cumulative: cumulative)
      end
    end
  end

  def by_client
    @by_client ||= build_slices(
      receipts.each_with_object(Hash.new(0)) { |r, h| h[r.client_name] += r.received_amount }
    )
  end

  def by_category
    @by_category ||= build_slices(
      fiscal_year.expenses.each_with_object(Hash.new(0)) { |e, h| h[Expense.category_label(e.category)] += e.amount }
    )
  end

  def totals
    @totals ||= {
      revenue: months.sum(&:revenue),
      expense: months.sum(&:expense),
      net: months.sum(&:net)
    }
  end

  private

  # The book's sales paid during this year, including earlier years' paid late.
  def receipts
    @receipts ||= fiscal_year.book.revenues.where(received_on: Date.new(fiscal_year.year).all_year).to_a
  end

  def build_slices(totals_by_label)
    grand_total = totals_by_label.values.sum
    return [] if grand_total.zero?

    totals_by_label
      .sort_by { |_label, amount| -amount }
      .map { |label, amount| Slice.new(label: label, amount: amount, pct: (amount * 100.0 / grand_total).round(1)) }
  end
end
