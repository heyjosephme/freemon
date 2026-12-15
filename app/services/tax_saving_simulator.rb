# frozen_string_literal: true

# What-if simulator for the big freelancer tax-saving instruments. For each,
# it re-runs the tax calculators with a hypothetical contribution and reports
# the actual tax saved (income + resident, plus 国保 for expense-type schemes)
# at a few preset monthly amounts and the legal maximum.
#
# Two kinds of instrument:
#   :income_deduction — 所得控除 (小規模企業共済, iDeCo). Lowers income & resident
#                       tax, but NOT 国保 (国保 ignores these deductions).
#   :business_expense — 必要経費 (経営セーフティ共済). Lowers 事業所得, so it also
#                       shrinks the 国保 base.
class TaxSavingSimulator
  PRESET_MONTHLY = [ 10_000, 30_000, 50_000 ].freeze

  # Each one's name and note are in config/locales
  # (services.tax_saving_simulator.…), in the language being read; the note is
  # given the year's limit.
  Instrument = Data.define(:key, :kind, :max_annual) do
    def name = I18n.t("services.tax_saving_simulator.#{key}.name")
    def note = I18n.t("services.tax_saving_simulator.#{key}.note", limit: Freemon::Yen.format(max_annual))
  end
  Scenario = Data.define(:annual, :monthly, :savings, :effective_rate, :at_max)
  Result = Data.define(:instrument, :scenarios, :max_savings)

  # Each instrument's kind and where its yearly limit is in TaxRules.national.
  INSTRUMENTS = {
    shokibo: [ :income_deduction, :small_enterprise_mutual_aid_limit ],
    ideco: [ :income_deduction, :ideco_limit ],
    sefuti: [ :business_expense, :safety_net_mutual_aid_limit ]
  }.freeze

  def initialize(fiscal_year, include_care: false)
    @fiscal_year = fiscal_year
    @include_care = include_care
  end

  def calculate
    {
      estimated: baseline_income_tax[:estimated] || baseline_resident[:estimated],
      income_tax_detail: baseline_income_tax,
      resident_detail: baseline_resident,
      marginal_rate: marginal_rate,
      income_marginal_rate: baseline_income_tax[:income_tax_marginal_rate],
      resident_rate_percent: baseline_resident[:rate_percent],
      taxable_income: baseline_income_tax[:taxable_income],
      results: instruments.map { |instrument| simulate(instrument) }
    }
  end

  def instruments
    rules = TaxRules.national(@fiscal_year.year)
    INSTRUMENTS.map { |key, (kind, limit)| Instrument.new(key:, kind:, max_annual: rules.fetch(limit)) }
  end

  private

  # Effective marginal rate on an additional 所得控除: income-tax bracket
  # (grossed up for the surtaxes on it) plus the resident-tax 所得割.
  def marginal_rate
    baseline_income_tax[:income_tax_marginal_rate] * (1 + baseline_income_tax[:surtax_rate]) +
      baseline_resident[:rate_percent] / 100.0
  end

  def baseline_resident
    @baseline_resident ||= ResidentTaxEstimator.new(baseline_income_tax).calculate
  end

  def baseline_income_tax
    @baseline_income_tax ||= IncomeTaxCalculator.new(@fiscal_year).calculate
  end

  def simulate(instrument)
    baseline = burden_for(instrument, 0)
    scenarios = contribution_amounts(instrument).map do |annual|
      savings = baseline - burden_for(instrument, annual)
      Scenario.new(
        annual: annual,
        monthly: annual / 12,
        savings: savings,
        effective_rate: (savings * 100.0 / annual).round(1),
        at_max: annual == instrument.max_annual
      )
    end
    Result.new(instrument: instrument, scenarios: scenarios, max_savings: scenarios.map(&:savings).max || 0)
  end

  def contribution_amounts(instrument)
    presets = PRESET_MONTHLY.map { |monthly| monthly * 12 }.select { |annual| annual < instrument.max_annual }
    (presets + [ instrument.max_annual ]).uniq.sort
  end

  def burden_for(instrument, annual)
    if instrument.kind == :income_deduction
      burden(extra_income_deductions: annual, include_health: false)
    else
      burden(extra_business_expenses: annual, include_health: true)
    end
  end

  # Total tax burden under a hypothetical contribution. Uses pre-withholding
  # income tax (total_tax) since withholding is constant and cancels in deltas.
  def burden(extra_income_deductions: 0, extra_business_expenses: 0, include_health: false)
    income = IncomeTaxCalculator.new(
      @fiscal_year,
      extra_income_deductions: extra_income_deductions,
      extra_business_expenses: extra_business_expenses
    ).calculate
    resident = ResidentTaxEstimator.new(income, extra_income_deductions: extra_income_deductions).calculate

    total = income[:total_tax] + resident[:total]
    total += HealthInsuranceEstimator.new(income, include_care: @include_care).calculate[:total] if include_health
    total
  end
end
