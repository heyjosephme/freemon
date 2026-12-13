# frozen_string_literal: true

require "test_helper"

class DocumentTotalsTest < ActiveSupport::TestCase
  test "tax-exclusive lines: tax is added once per rate, on that rate's total, rounded down" do
    totals = totals_for([ [ 1, 333, :standard ], [ 1, 333, :standard ], [ 3, 105, :reduced ], [ 1, 200, :exempt ] ])
    standard, reduced, exempt = totals.groups

    # 10%: 333 + 333 = 666 → 66.6 → ¥66 (per line it would be 33 + 33, the same here)
    assert_equal [ 666, 66, 732 ], [ standard.net, standard.tax, standard.gross ]
    # 8%: 3 × 105 = 315 → 25.2 → ¥25
    assert_equal [ 315, 25, 340 ], [ reduced.net, reduced.tax, reduced.gross ]
    # 対象外: no tax
    assert_equal [ 200, 0, 200 ], [ exempt.net, exempt.tax, exempt.gross ]

    assert_equal 1_181, totals.subtotal   # 666 + 315 + 200
    assert_equal 91, totals.tax           # 66 + 25
    assert_equal 1_272, totals.total      # 732 + 340 + 200
    assert_equal 1_272, totals.amount_due
  end

  test "per-rate rounding: three ¥15 lines are taxed ¥4 together, not ¥1 each" do
    # 45 × 10% = 4.5 → ¥4; line by line it would be 1.5 → ¥1, three times = ¥3
    assert_equal 4, totals_for([ [ 1, 15, :standard ] ] * 3).tax
  end

  test "tax-inclusive lines: tax is taken out of each rate's total, rounded down" do
    totals = totals_for([ [ 1, 1_000, :standard ], [ 2, 540, :reduced ], [ 1, 200, :exempt ] ], tax_inclusive: true)
    standard, reduced, exempt = totals.groups

    # 10%: 1,000 × 10 / 110 = 90.9 → ¥90, so ¥910 before tax
    assert_equal [ 910, 90, 1_000 ], [ standard.net, standard.tax, standard.gross ]
    # 8%: 1,080 × 8 / 108 = ¥80, so ¥1,000 before tax
    assert_equal [ 1_000, 80, 1_080 ], [ reduced.net, reduced.tax, reduced.gross ]
    assert_equal [ 200, 0, 200 ], [ exempt.net, exempt.tax, exempt.gross ]

    assert_equal 2_110, totals.subtotal  # 910 + 1,000 + 200
    assert_equal 170, totals.tax
    assert_equal 2_280, totals.total     # what was entered: 1,000 + 1,080 + 200
  end

  test "the same price means a different total entered tax-exclusive or tax-inclusive" do
    assert_equal 110_000, totals_for([ [ 1, 100_000, :standard ] ]).total
    assert_equal 100_000, totals_for([ [ 1, 100_000, :standard ] ], tax_inclusive: true).total
    # 100,000 × 10 / 110 = 9,090.9 → ¥9,090
    assert_equal 9_090, totals_for([ [ 1, 100_000, :standard ] ], tax_inclusive: true).tax
  end

  test "a fractional quantity's line amount is rounded down to whole yen" do
    # 1.5 × 333 = 499.5 → ¥499; 1.15 × 100 = ¥115 exactly (no float error)
    assert_equal 499, DocumentLine.new(quantity: "1.5", unit_price: 333).amount
    assert_equal 115, DocumentLine.new(quantity: "1.15", unit_price: 100).amount
  end

  test "withholding up to ¥1,000,000 is 10.21% of the tax-exclusive amount, rounded down" do
    totals = totals_for([ [ 1, 333_333, :standard ] ], withholding: true)

    assert_equal 366_666, totals.total            # 333,333 + 33,333 (33,333.3 → 33,333)
    assert_equal 34_033, totals.withholding_tax   # 333,333 × 10.21% = 34,033.29 → 34,033
    assert_equal 332_633, totals.amount_due       # 366,666 − 34,033

    # Exactly ¥1,000,000 is still all at 10.21%
    assert_equal 102_100, totals_for([ [ 1, 1_000_000, :standard ] ], withholding: true).withholding_tax
  end

  test "withholding above ¥1,000,000 is 20.42% on the part over it" do
    totals = totals_for([ [ 1, 1_500_000, :standard ] ], withholding: true)

    assert_equal 1_650_000, totals.total
    assert_equal 204_200, totals.withholding_tax  # 102,100 + 500,000 × 20.42% (102,100)
    assert_equal 1_445_800, totals.amount_due

    # 1,000,001: 102,100 + 1 × 20.42% (0.2 → 0)
    assert_equal 102_100, totals_for([ [ 1, 1_000_001, :standard ] ], withholding: true).withholding_tax
    # 1,234,567: 102,100 + 234,567 × 20.42% (47,898.58 → 47,898)
    assert_equal 149_998, totals_for([ [ 1, 1_234_567, :standard ] ], withholding: true).withholding_tax
  end

  test "withholding on a tax-inclusive document is still on the tax-exclusive amount" do
    totals = totals_for([ [ 1, 110_000, :standard ] ], tax_inclusive: true, withholding: true)

    assert_equal 100_000, totals.subtotal
    assert_equal 10_210, totals.withholding_tax  # 100,000 × 10.21%
    assert_equal 99_790, totals.amount_due       # 110,000 − 10,210
  end

  test "nothing is withheld unless the document asks for it" do
    assert_equal 0, totals_for([ [ 1, 500_000, :standard ] ]).withholding_tax
  end

  private

  def totals_for(lines, **options)
    DocumentTotals.new(lines.map { |quantity, unit_price, tax_rate| DocumentLine.new(quantity:, unit_price:, tax_rate:) }, **options)
  end
end
