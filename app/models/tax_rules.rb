# frozen_string_literal: true

# Every tax rule the app applies, in one place, by the year it applies to.
# docs/tax_rules_audit.md is the source of each value (with the official page it
# was checked against); change a value there and here together.
#
# Three tables, each keyed by the year its rules are set for:
#   NATIONAL   所得税 and 消費税, by 年分 (the calendar year of the income)
#   RESIDENT   住民税, by the 年度 it is levied in (年分 + 1)
#   HEALTH     国民健康保険料 (特別区 common rates), by 年度 (年分 + 1)
#
# An entry lists only what changed from the year before; a lookup merges every
# entry up to the year asked for. A year after the last entry gets the latest
# values and `estimated?` (as does a year before the first, which isn't in the
# table either): the calculators pass that on, and the pages say which year's
# rules they used.
#
# Rules that change on a date rather than by year (the 2割 and 3割特例, the
# 経過措置 for purchases from non-invoice suppliers, the 少額特例 limit, the
# 償却資産税 免税点, the 確定申告 deadlines) are methods below the tables.
#
# Adding a year: add an entry with what changed (or an empty hash when nothing
# did, which makes the year known rather than estimated), its figures to
# test/models/tax_rules_test.rb with the source in a comment, and a row to the
# audit. TaxRulesTest fails once the calendar year is past NATIONAL's last year.
module TaxRules
  INFINITY = Float::INFINITY

  NATIONAL = {
    # 令和6年分
    2024 => {
      # 基礎控除 by 合計所得金額: [up to and including, amount]. NTA No.1199
      basic_deduction: [ [ 24_000_000, 480_000 ], [ 24_500_000, 320_000 ], [ 25_000_000, 160_000 ], [ INFINITY, 0 ] ],
      # 給与所得控除 by 給与収入: [up to and including, percent, plus]. NTA No.1410
      salary_deduction: [
        [ 1_625_000, 0, 550_000 ], [ 1_800_000, 40, -100_000 ], [ 3_600_000, 30, 80_000 ],
        [ 6_600_000, 20, 440_000 ], [ 8_500_000, 10, 1_100_000 ], [ INFINITY, 0, 1_950_000 ]
      ],
      # 所得税 by 課税所得: [up to and including, percent, 控除額]. NTA No.2260 (平成27年分以後)
      income_tax_brackets: [
        [ 1_949_000, 5, 0 ], [ 3_299_000, 10, 97_500 ], [ 6_949_000, 20, 427_500 ], [ 8_999_000, 23, 636_000 ],
        [ 17_999_000, 33, 1_536_000 ], [ 39_999_000, 40, 2_796_000 ], [ INFINITY, 45, 4_796_000 ]
      ],
      # Taxes on 基準所得税額, in basis points. 復興特別所得税 2.1%. NTA No.2260
      surtaxes: { reconstruction: 210 },
      # 青色申告特別控除 by 記帳方式 and 提出方法. NTA No.2072: 65万 needs e-Tax (or 優良な電子帳簿,
      # which the app doesn't ask about, so a paper filer gets 55万), 55万 正規の簿記 on paper,
      # 10万 otherwise. 55万 and 65万 also need the return in by the deadline.
      blue_deductions: { double_entry_e_tax: 650_000, double_entry_paper: 550_000, simplified: 100_000 },
      # Whether the law has a higher tier the settings don't offer (2027's 75万).
      blue_deduction_tier_not_offered: false,
      # 節税シミュレーター: yearly limits. iDeCo 第1号被保険者 68,000/月 (MHLW); 小規模企業共済
      # 70,000/月 (中小機構); 経営セーフティ共済 200,000/月 (中小機構).
      ideco_limit: 816_000,
      small_enterprise_mutual_aid_limit: 840_000,
      safety_net_mutual_aid_limit: 2_400_000
    },
    # 令和7年分 (令和7年度改正, 令和7年法律第13号): 基礎控除 tiered, 給与所得控除 min 65万. NTA No.1199, No.1410
    2025 => {
      basic_deduction: [
        [ 1_320_000, 950_000 ], [ 3_360_000, 880_000 ], [ 4_890_000, 680_000 ], [ 6_550_000, 630_000 ],
        [ 23_500_000, 580_000 ], [ 24_000_000, 480_000 ], [ 24_500_000, 320_000 ], [ 25_000_000, 160_000 ], [ INFINITY, 0 ]
      ],
      salary_deduction: [
        [ 1_900_000, 0, 650_000 ], [ 3_600_000, 30, 80_000 ],
        [ 6_600_000, 20, 440_000 ], [ 8_500_000, 10, 1_100_000 ], [ INFINITY, 0, 1_950_000 ]
      ]
    },
    # 令和8年分 (令和8年度改正, 令和8年法律第12号): 基礎控除 62万 + 42万 / 5万, 給与所得控除 min 74万
    # (69万 + 5万 for 令和8・9年分). iDeCo 75,000/月 from 2026-12-01: 68,000 × 11 + 75,000.
    2026 => {
      basic_deduction: [
        [ 4_890_000, 1_040_000 ], [ 6_550_000, 670_000 ], [ 23_500_000, 620_000 ],
        [ 24_000_000, 480_000 ], [ 24_500_000, 320_000 ], [ 25_000_000, 160_000 ], [ INFINITY, 0 ]
      ],
      salary_deduction: [
        [ 2_200_000, 0, 740_000 ], [ 3_600_000, 30, 80_000 ],
        [ 6_600_000, 20, 440_000 ], [ 8_500_000, 10, 1_100_000 ], [ INFINITY, 0, 1_950_000 ]
      ],
      ideco_limit: 823_000
    },
    # 令和9年分: 基礎控除 and 給与所得控除 as 令和8年分. 復興 1.1% + 防衛特別所得税 1% (still 2.1% in all;
    # NTA No.2260 ※3). 青色申告特別控除 (措法25の2 as amended): 65万 with 正規の簿記 and e-Tax, at most
    # 10万 on paper. The new 75万 tier needs 優良な電子帳簿 or デジタルシームレス保存 and a 届出, which the
    # app doesn't ask about, so it isn't offered. The loss of the 10万 for 簡易簿記 filers whose 前々年 収入
    # was over 1,000万 isn't modelled. iDeCo 75,000/月.
    #
    # Enacted for 令和10年分, to enter when 2028 is added: 基礎控除 99万 (合計所得 ≤132万) / 62万, 給与所得控除
    # min 69万 (where its 30% band starts is unsure: see the audit). The 3割特例 continues (below).
    2027 => {
      surtaxes: { reconstruction: 110, defense: 100 },
      blue_deductions: { double_entry_e_tax: 650_000, double_entry_paper: 100_000, simplified: 100_000 },
      blue_deduction_tier_not_offered: true,
      ideco_limit: 900_000
    }
  }.freeze

  # 住民税 (特別区), by 年度. 練馬区 区税つうしん2026, 総務省.
  RESIDENT = {
    # 令和6年度. 所得割 10% (特別区民税 6% + 都民税 4%); 均等割 5,000 (区 3,000 + 都 1,000 + 森林環境税 1,000,
    # levied from 令和6年度); 基礎控除 43万 (合計所得 ≤2,400万; the tiers above aren't modelled);
    # 調整控除 2,500 (the common case only).
    2024 => { rate_percent: 10, per_capita: 5_000, basic_deduction: 430_000, adjustment_credit: 2_500 },
    2025 => {},
    # 令和8年度. The 給与所得控除 min 65万 applies from this 年度 and 74万 from 令和9年度, the same
    # as 所得税 in the year before, so 住民税 reuses 所得税's 給与所得.
    #
    # 令和9年度: 基礎控除 is unsure (the 令和8 大綱 says it will be reviewed; nothing decided yet), so
    # there is no entry and 2026年分 is estimated with 令和8年度's.
    2026 => {}
  }.freeze

  # 国民健康保険料, 特別区 common rates, by 年度. 新宿区「保険料の計算方法について」.
  # Each part: 所得割 in basis points, 均等割 a person, 賦課限度額. The base is 総所得金額等 − 43万.
  # 介護分 applies to ages 40–64; 子ども・子育て支援金分 (from 令和8年度) to the 均等割 of each person aged 18+.
  HEALTH = {
    2024 => {
      basic_deduction: 430_000,
      medical: { bps: 869, per_capita: 49_100, cap: 650_000 },
      support: { bps: 280, per_capita: 16_500, cap: 240_000 },
      care: { bps: 216, per_capita: 16_500, cap: 170_000 },
      children: nil
    },
    2025 => {
      medical: { bps: 771, per_capita: 47_300, cap: 660_000 },
      support: { bps: 269, per_capita: 16_800, cap: 260_000 },
      care: { bps: 225, per_capita: 16_600, cap: 170_000 }
    },
    # 令和9年度: unsure (特別区 decides in January–February; the national caps are only proposed).
    2026 => {
      medical: { bps: 751, per_capita: 47_600, cap: 670_000 },
      support: { bps: 280, per_capita: 17_600, cap: 260_000 },
      care: { bps: 243, per_capita: 17_800, cap: 170_000 },
      children: { bps: 27, per_capita: 1_873, cap: 30_000 }
    }
  }.freeze

  # One year's rules. `year` is what was asked for, `based_on` the year whose values these are.
  Rules = Data.define(:year, :based_on, :values) do
    def estimated? = year != based_on
    def fetch(key) = values.fetch(key)
  end

  # 所得税 and 消費税 for a 年分.
  def self.national(year) = lookup(NATIONAL, year)

  # 住民税 on a 年分's income, levied in the following 年度.
  def self.resident(year) = lookup(RESIDENT, year + 1)

  # 国民健康保険料 on a 年分's income, for the following 年度.
  def self.health(year) = lookup(HEALTH, year + 1)

  # The last 年分 the table knows.
  def self.last_year = NATIONAL.keys.max

  def self.lookup(table, key)
    years = table.keys.sort
    based_on = key.clamp(years.first, years.last)
    values = years.take_while { |year| year <= based_on }.reduce({}) { |merged, year| merged.merge(table.fetch(year)) }
    Rules.new(year: key, based_on:, values:)
  end
  private_class_method :lookup

  # The amount of a [up to and including, amount] tier list for a figure.
  def self.tier(tiers, figure) = tiers.find { |limit, _| figure <= limit }.last

  # --- 消費税

  STANDARD_RATE = 10 # percent: 国 7.8% + 地方 2.2%. NTA No.6303. 8% sales aren't separated (see the audit).

  # みなし仕入率 by 事業区分 (第一種〜第六種事業), percent. NTA No.6505.
  DEEMED_PURCHASE_RATES = { 1 => 90, 2 => 80, 3 => 70, 4 => 60, 5 => 50, 6 => 40 }.freeze

  # 2割特例: 課税期間 including 2023-10-01 to 2026-09-30, so 令和5年分 to 令和8年分 for an individual.
  # 3割特例 (individuals only, 平成28年改正法附則51の3): 令和9年分 and 令和10年分.
  TWENTY_PERCENT_SPECIAL_YEARS = 2023..2026
  THIRTY_PERCENT_SPECIAL_YEARS = 2027..2028
  SPECIAL_PERCENT = { twenty_percent: 20, thirty_percent: 30 }.freeze

  # The ways a 年分's 消費税 can be settled, in the order the settings list them.
  def self.consumption_tax_methods(year)
    [ :exempt, :standard, :simplified,
      (:twenty_percent if year.in?(TWENTY_PERCENT_SPECIAL_YEARS)),
      (:thirty_percent if year.in?(THIRTY_PERCENT_SPECIAL_YEARS)) ].compact
  end

  # 経過措置: the share of the tax on a purchase from a supplier without a 適格請求書 that 本則課税
  # may still credit, by the purchase date (平成28年改正法附則52・53 as amended in 令和8年度;
  # MOF 解説 pp.848-849). The yearly ¥1億 cap per supplier (from 令和9年分) isn't modelled.
  TRANSITIONAL_CREDIT = [
    [ Date.new(2023, 10, 1)...Date.new(2026, 10, 1), 80 ],
    [ Date.new(2026, 10, 1)...Date.new(2028, 10, 1), 70 ],
    [ Date.new(2028, 10, 1)...Date.new(2030, 10, 1), 50 ],
    [ Date.new(2030, 10, 1)...Date.new(2031, 10, 1), 30 ]
  ].freeze

  def self.transitional_credit_percent(date) = TRANSITIONAL_CREDIT.find { |period, _| period.cover?(date) }&.last || 0

  # --- 源泉徴収 on 報酬・料金: 10.21% up to ¥1,000,000, 20.42% above, on the amount before 消費税 when
  # that is shown separately. Unchanged from 令和9年 (復興 1.1% + 防衛 1%). NTA No.2795, No.6929.
  WITHHOLDING_THRESHOLD = 1_000_000
  WITHHOLDING_BASIS_POINTS = 1_021
  WITHHOLDING_UPPER_BASIS_POINTS = 2_042

  # --- 減価償却 (NTA No.2100)

  IMMEDIATE_LIMIT = 100_000 # 少額の減価償却資産: under this, expensed when bought
  LUMP_SUM_LIMIT = 200_000  # 一括償却資産: from IMMEDIATE_LIMIT to under this, a third a year
  # 少額減価償却資産の特例 (措法28条の2, 青色申告 only): under 30万, or under 40万 for assets acquired from
  # 2026-04-01, up to 300万 a year. It covers purchases until 2029-03-31 unless extended; that end isn't
  # enforced yet.
  SMALL_ASSET_LIMIT = 400_000
  SMALL_ASSET_LIMIT_BEFORE_RAISE = 300_000
  SMALL_ASSET_LIMIT_RAISED_ON = Date.new(2026, 4, 1)
  SMALL_ASSET_ANNUAL_CAP = 3_000_000

  def self.small_asset_limit(date) = date && date < SMALL_ASSET_LIMIT_RAISED_ON ? SMALL_ASSET_LIMIT_BEFORE_RAISE : SMALL_ASSET_LIMIT

  # --- 償却資産税 (東京都主税局, 総務省)

  FIXED_ASSET_TAX_RATE_BP = 140 # 標準税率 1.4%
  # 免税点 by 年度: 150万, 180万 from 令和9年度 (2027).
  def self.fixed_asset_exemption_point(levy_year) = levy_year >= 2027 ? 1_800_000 : 1_500_000

  # --- 確定申告 deadlines

  # 所得税 by 3/15 and an individual's 消費税 by 3/31 of the following year, moved to the next weekday
  # when that is a weekend (NTA 主な国税の納期限). Holidays aren't looked up: no national holiday falls
  # on 3/15 or 3/31, or on a Monday after either, so weekends are all that can move them.
  FILING_DEADLINES = { income_tax: [ 3, 15 ], consumption_tax: [ 3, 31 ] }.freeze

  def self.filing_deadlines(year)
    FILING_DEADLINES.transform_values do |month, day|
      date = Date.new(year + 1, month, day)
      date += 1 while date.saturday? || date.sunday?
      date
    end
  end
end
