# frozen_string_literal: true

# The amounts on a 請求書 or 領収書, in integer yen.
#
# 消費税 is worked out once per tax rate on that rate's total, never per line,
# and rounded down, as 適格請求書 requires. Lines are entered tax-exclusive
# (tax is added on top) or tax-inclusive (tax is taken out of the total).
#
# 源泉徴収 is on the tax-exclusive amount: 10.21% up to ¥1,000,000 and 20.42%
# on the part above it, rounded down. It reduces the amount billed, not the sale.
class DocumentTotals
  WITHHOLDING_THRESHOLD = 1_000_000
  WITHHOLDING_BASIS_POINTS = 1_021        # 10.21%
  WITHHOLDING_UPPER_BASIS_POINTS = 2_042  # 20.42%

  # One tax rate's share. `percent` is nil for 対象外.
  Group = Data.define(:tax_rate, :percent, :net, :tax, :gross)

  attr_reader :groups

  def initialize(lines, tax_inclusive: false, withholding: false)
    @tax_inclusive = tax_inclusive
    @withholding = withholding
    @groups = DocumentLine::RATES.filter_map do |tax_rate, percent|
      rate_lines = lines.select { |line| line.tax_rate == tax_rate }
      group(tax_rate, percent, rate_lines.sum(&:amount)) if rate_lines.any?
    end
  end

  # Tax-exclusive total.
  def subtotal = groups.sum(&:net)

  def tax = groups.sum(&:tax)

  # Tax-inclusive total, before withholding. This is the sale.
  def total = groups.sum(&:gross)

  def withholding_tax
    return 0 unless @withholding && subtotal.positive?

    if subtotal <= WITHHOLDING_THRESHOLD
      subtotal * WITHHOLDING_BASIS_POINTS / 10_000
    else
      WITHHOLDING_THRESHOLD * WITHHOLDING_BASIS_POINTS / 10_000 +
        (subtotal - WITHHOLDING_THRESHOLD) * WITHHOLDING_UPPER_BASIS_POINTS / 10_000
    end
  end

  # What the client pays (請求金額) or paid (領収金額).
  def amount_due = total - withholding_tax

  private

  def group(tax_rate, percent, sum)
    if percent.nil?
      Group.new(tax_rate:, percent:, net: sum, tax: 0, gross: sum)
    elsif @tax_inclusive
      tax = sum * percent / (100 + percent)
      Group.new(tax_rate:, percent:, net: sum - tax, tax:, gross: sum)
    else
      tax = sum * percent / 100
      Group.new(tax_rate:, percent:, net: sum, tax:, gross: sum + tax)
    end
  end
end
