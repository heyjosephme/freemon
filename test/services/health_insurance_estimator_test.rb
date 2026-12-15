# frozen_string_literal: true

require "test_helper"

# 国保 on a 年分's income is levied for the following 年度, at that 年度's 特別区 rates (TaxRules.health).
class HealthInsuranceEstimatorTest < ActiveSupport::TestCase
  def estimate(year, total_income, **options) = HealthInsuranceEstimator.new({ year:, total_income: }, **options).calculate

  test "2024 income, 令和7年度 rates: medical + support from income, care excluded by default" do
    result = estimate(2024, 3_350_000)

    assert_equal 2_920_000, result[:base]      # 3,350,000 − 430,000
    assert_equal 272_432, result[:medical]     # 2,920,000 × 7.71% + 47,300
    assert_equal 95_348, result[:support]      # 2,920,000 × 2.69% + 16,800
    assert_equal 0, result[:care]
    assert_equal 0, result[:children]          # not levied before 令和8年度
    assert_equal 367_780, result[:total]
    assert_not result[:estimated]
  end

  test "care component included when requested (ages 40-64), at 2.25% (the app had 2.29%, which no year used)" do
    result = estimate(2024, 3_350_000, include_care: true)

    assert_equal 82_300, result[:care]         # 2,920,000 × 2.25% + 16,600
    assert_equal 450_080, result[:total]
  end

  test "2025 income, 令和8年度 rates, with the new 子ども・子育て支援金分" do
    result = estimate(2025, 3_350_000)

    assert_equal 266_892, result[:medical]     # 2,920,000 × 7.51% + 47,600
    assert_equal 99_360, result[:support]      # 2,920,000 × 2.80% + 17,600
    assert_equal 9_757, result[:children]      # 2,920,000 × 0.27% + 1,873
    # 8,229 more than at 令和7年度 rates (367,780)
    assert_equal 376_009, result[:total]
    assert_equal 88_756, estimate(2025, 3_350_000, include_care: true)[:care] # 2,920,000 × 2.43% + 17,800
  end

  test "each component is capped at high income, at its 年度's 賦課限度額" do
    before = estimate(2024, 50_000_000)
    assert_equal [ 660_000, 260_000 ], [ before[:medical], before[:support] ] # the app had 650,000 / 240,000

    after = estimate(2025, 50_000_000)
    assert_equal [ 670_000, 260_000, 30_000 ], [ after[:medical], after[:support], after[:children] ]
  end

  test "2026 income is levied in 令和9年度, whose rates aren't published: 令和8年度's, marked estimated" do
    result = estimate(2026, 3_350_000)

    assert result[:estimated]
    assert_equal 2026, result[:rules_year]
    assert_equal 376_009, result[:total]
  end

  test "only per-capita charges when income is below the basic deduction" do
    result = estimate(2024, 200_000)

    assert_equal 0, result[:base]
    assert_equal 47_300 + 16_800, result[:total] # 均等割 only
  end
end
