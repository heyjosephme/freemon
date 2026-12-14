# frozen_string_literal: true

require "test_helper"

# Two books with the same years, account codes and document numbers, side by
# side. Nothing one of them does reaches the other.
class TwoBooksTest < ActiveSupport::TestCase
  setup do
    @mine = create_book(name: "自分の帳簿")
    @theirs = create_book(name: "他人の帳簿")
  end

  test "both books can have the same year, and each only once" do
    @mine.fiscal_years.create!(year: 2099)
    @theirs.fiscal_years.create!(year: 2099)

    again = @mine.fiscal_years.new(year: 2099)
    assert_not again.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { again.save!(validate: false) }
  end

  test "a year's neighbours are the same book's" do
    mine = [ 2097, 2098, 2099 ].map { |year| @mine.fiscal_years.create!(year: year) }
    theirs = [ 2097, 2099 ].map { |year| @theirs.fiscal_years.create!(year: year) }
    lone = @theirs.fiscal_years.create!(year: 2095)

    assert_equal [ mine.first, mine.last ], [ mine.second.previous_year, mine.second.following_year ]
    assert_equal [ nil, nil ], [ theirs.last.previous_year, theirs.first.following_year ] # mine has 2098; theirs doesn't
    assert_equal [ nil, nil ], [ lone.previous_year, lone.following_year ]
  end

  test "last year's 消費税 is carried in from the same book only" do
    # Theirs pays ¥200,000 on 2098's sales in 2099; mine had no 2098 sales at all.
    @theirs.fiscal_years.create!(year: 2098, consumption_tax_timing: :when_paid)
           .revenues.create!(client_name: "他人商事", amount: 11_000_000, date: Date.new(2098, 6, 30))
    @mine.fiscal_years.create!(year: 2098, consumption_tax_timing: :when_paid)
    mine = @mine.fiscal_years.create!(year: 2099)
    theirs = @theirs.fiscal_years.create!(year: 2099)

    assert_equal 200_000, theirs.consumption_tax_carried_in # 11,000,000 × 10/110 × 20% (2割特例)
    assert_equal 0, mine.consumption_tax_carried_in
    assert_equal 0, IncomeTaxCalculator.new(mine).calculate[:consumption_tax_expense]
  end

  test "home, the latest year and the year to start next are each book's own" do
    travel_to Time.zone.local(2098, 6, 10) do
      @mine.fiscal_years.create!(year: 2096)
      this_year = @theirs.fiscal_years.create!(year: 2098)
      @theirs.fiscal_years.create!(year: 2097)

      assert_equal 2096, @mine.fiscal_years.home.year
      assert_equal this_year, @theirs.fiscal_years.home
      assert_equal [ 2096, 2098 ], [ @mine.fiscal_years.latest.year, @theirs.fiscal_years.latest.year ]
      assert_equal [ 2098, 2096 ], [ @mine.fiscal_years.suggested_new_year, @theirs.fiscal_years.suggested_new_year ]
      assert_nil create_book.fiscal_years.home
    end
  end

  test "a year counts the depreciation of its own book's assets only" do
    asset = { description: "カメラ", amount: 480_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 5,
              category: :equipment, date: Date.new(2098, 6, 10) }
    @theirs.fiscal_years.create!(year: 2098).expenses.create!(asset)
    @mine.fiscal_years.create!(year: 2098)
    mine = @mine.fiscal_years.create!(year: 2099)
    theirs = @theirs.fiscal_years.create!(year: 2099)

    assert_equal 96_000, theirs.total_expenses # 480,000 × 0.200
    assert_equal 0, mine.total_expenses
    assert_empty mine.depreciable_assets
    assert_empty mine.depreciation_table_assets
  end

  test "償却資産税 values the book's own assets only" do
    theirs = @theirs.fiscal_years.create!(year: 2099)
    theirs.expenses.create!(description: "他人の機械", amount: 2_400_000, kind: :asset, accounting_method: :normal_depreciation,
                            useful_life: 10, category: :equipment, date: Date.new(2099, 2, 1))
    mine = @mine.fiscal_years.create!(year: 2099)

    assert_equal 1, FixedAssetTaxEstimator.new(theirs).calculate[:rows].size
    assert_empty FixedAssetTaxEstimator.new(mine).calculate[:rows]
  end

  test "複製 into next January needs the next year in the same book" do
    december = @mine.fiscal_years.create!(year: 2098).revenues.create!(client_name: "テスト社", amount: 100_000, date: Date.new(2098, 12, 25))
    @theirs.fiscal_years.create!(year: 2099)

    assert_nil december.next_month_fiscal_year # theirs has 2099; mine doesn't yet

    next_year = @mine.fiscal_years.create!(year: 2099)
    assert_equal next_year, december.next_month_fiscal_year
  end
end
