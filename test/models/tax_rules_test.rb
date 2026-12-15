# frozen_string_literal: true

require "test_helper"

# The headline figures of each year in TaxRules, against the official page each was
# checked on (docs/tax_rules_audit.md). A year added to the table gets a test here.
class TaxRulesTest < ActiveSupport::TestCase
  def basic(year, income) = TaxRules.tier(TaxRules.national(year).fetch(:basic_deduction), income)

  # This fails on January 1st of the year after the table's last 年分: add that year's rules
  # (TaxRules, "Adding a year"), with a test here and a row in the audit.
  test "the table reaches this year" do
    assert_operator Date.current.year, :<=, TaxRules.last_year,
      "TaxRules ends at #{TaxRules.last_year}: add #{Date.current.year}'s rules (see the comment at the top of app/models/tax_rules.rb)"
  end

  # 令和6年分. 基礎控除 https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1199.htm
  # 給与所得控除 https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1410.htm
  # 青色申告特別控除 https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2072.htm
  test "2024" do
    rules = TaxRules.national(2024)

    assert_equal 480_000, basic(2024, 3_000_000)
    assert_equal 320_000, basic(2024, 24_100_000)
    assert_equal [ 1_625_000, 0, 550_000 ], rules.fetch(:salary_deduction).first
    assert_equal({ reconstruction: 210 }, rules.fetch(:surtaxes))
    assert_equal({ double_entry_e_tax: 650_000, double_entry_paper: 550_000, simplified: 100_000 }, rules.fetch(:blue_deductions))
    assert_equal 816_000, rules.fetch(:ideco_limit) # 68,000 a month, https://www.mhlw.go.jp/web_magazine/column/20261020.html
  end

  # 令和7年分 (令和7年度改正). https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1199.htm,
  # https://www.nta.go.jp/users/gensen/2025kiso/index.htm
  test "2025" do
    assert_equal 950_000, basic(2025, 1_320_000)
    assert_equal 880_000, basic(2025, 3_360_000)
    assert_equal 680_000, basic(2025, 4_890_000)
    assert_equal 630_000, basic(2025, 6_550_000)
    assert_equal 580_000, basic(2025, 23_500_000)
    assert_equal 480_000, basic(2025, 24_000_000)
    assert_equal [ 1_900_000, 0, 650_000 ], TaxRules.national(2025).fetch(:salary_deduction).first
  end

  # 令和8年分 (令和8年度改正, 令和8年法律第12号). https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1199.htm,
  # https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/1410.htm, https://www.mof.go.jp/about_mof/bills/221diet/st080220y.pdf
  test "2026" do
    rules = TaxRules.national(2026)

    assert_equal 1_040_000, basic(2026, 4_890_000)
    assert_equal 670_000, basic(2026, 6_550_000)
    assert_equal 620_000, basic(2026, 23_500_000)
    assert_equal 480_000, basic(2026, 24_000_000)
    assert_equal [ 2_200_000, 0, 740_000 ], rules.fetch(:salary_deduction).first
    assert_equal 823_000, rules.fetch(:ideco_limit) # 68,000 × 11 + 75,000 from 2026-12-01
    assert_equal({ reconstruction: 210 }, rules.fetch(:surtaxes))
  end

  # 令和9年分. 防衛特別所得税: https://www.nta.go.jp/taxes/shiraberu/taxanswer/shotoku/2260.htm (※3).
  # 青色申告特別控除: https://www.nta.go.jp/taxes/shiraberu/shinkoku/kojin_jigyo/0026011-122.pdf
  # iDeCo: https://www.ideco-koushiki.jp/library/pdf/notice202612-01.pdf
  test "2027" do
    rules = TaxRules.national(2027)

    assert_not rules.estimated?
    assert_equal 1_040_000, basic(2027, 4_890_000) # 令和8・9年分
    assert_equal [ 2_200_000, 0, 740_000 ], rules.fetch(:salary_deduction).first
    assert_equal({ reconstruction: 110, defense: 100 }, rules.fetch(:surtaxes))
    assert_equal 210, rules.fetch(:surtaxes).values.sum
    assert_equal({ double_entry_e_tax: 650_000, double_entry_paper: 100_000, simplified: 100_000 }, rules.fetch(:blue_deductions))
    assert rules.fetch(:blue_deduction_tier_not_offered) # the 75万 tier
    assert_equal 900_000, rules.fetch(:ideco_limit)
  end

  test "a year outside the table borrows the nearest year's rules and is marked estimated" do
    after = TaxRules.national(TaxRules.last_year + 1)
    assert after.estimated?
    assert_equal TaxRules.last_year, after.based_on

    before = TaxRules.national(2020)
    assert before.estimated?
    assert_equal 2024, before.based_on
  end

  # 住民税 by 年度: https://www.city.nerima.tokyo.jp/kurashi/zei/others/kuzeitushin.files/kuzeistuushin2026.pdf
  # 国保 by 年度: https://www.city.shinjuku.lg.jp/hoken/hoken01_001028.html
  test "住民税 and 国保 are keyed by the 年度 after the income year" do
    assert_equal 430_000, TaxRules.resident(2025).fetch(:basic_deduction)
    assert_not TaxRules.resident(2025).estimated? # 令和8年度
    assert TaxRules.resident(2026).estimated?     # 令和9年度: not decided

    assert_equal({ bps: 771, per_capita: 47_300, cap: 660_000 }, TaxRules.health(2024).fetch(:medical)) # 令和7年度
    assert_equal({ bps: 751, per_capita: 47_600, cap: 670_000 }, TaxRules.health(2025).fetch(:medical)) # 令和8年度
    assert_equal({ bps: 27, per_capita: 1_873, cap: 30_000 }, TaxRules.health(2025).fetch(:children))
    assert_nil TaxRules.health(2024).fetch(:children)
  end

  # https://www.mof.go.jp/tax_policy/tax_reform/outline/fy2026/explanation/PDF/p0823-0860.pdf (pp.848-849)
  test "the 経過措置 goes by the purchase date" do
    assert_equal 80, TaxRules.transitional_credit_percent(Date.new(2026, 9, 30))
    assert_equal 70, TaxRules.transitional_credit_percent(Date.new(2026, 10, 1))
    assert_equal 50, TaxRules.transitional_credit_percent(Date.new(2028, 10, 1))
    assert_equal 30, TaxRules.transitional_credit_percent(Date.new(2030, 10, 1))
    assert_equal 0, TaxRules.transitional_credit_percent(Date.new(2031, 10, 1))
    assert_equal 0, TaxRules.transitional_credit_percent(Date.new(2023, 9, 30)) # before インボイス
  end

  # https://www.nta.go.jp/taxes/nozei/nofu/24200042/noufu_kigen.htm
  test "a 確定申告 deadline on a weekend moves to the Monday" do
    assert_equal({ income_tax: Date.new(2026, 3, 16), consumption_tax: Date.new(2026, 3, 31) }, TaxRules.filing_deadlines(2025))
    assert_equal({ income_tax: Date.new(2027, 3, 15), consumption_tax: Date.new(2027, 3, 31) }, TaxRules.filing_deadlines(2026))
    assert_equal Date.new(2029, 4, 2), TaxRules.filing_deadlines(2028)[:consumption_tax] # 3/31/2029 is a Saturday
  end

  test "the 少額特例 limit and the 償却資産税 免税点 go by date and 年度" do
    assert_equal 300_000, TaxRules.small_asset_limit(Date.new(2026, 3, 31))
    assert_equal 400_000, TaxRules.small_asset_limit(Date.new(2026, 4, 1))
    assert_equal 1_500_000, TaxRules.fixed_asset_exemption_point(2026)
    assert_equal 1_800_000, TaxRules.fixed_asset_exemption_point(2027)
  end
end
