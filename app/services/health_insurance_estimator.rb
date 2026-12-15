# frozen_string_literal: true

# Estimates 国民健康保険料 (National Health Insurance) for a fiscal year from an
# IncomeTaxCalculator result hash, at 特別区's common rates for the 年度 it is
# levied in (TaxRules.health: the year after). Highly municipality-dependent.
# Rates are basis points (bps) so the math stays integer-exact. Low-income 軽減
# (7/5/2割) is NOT modeled. One person: the 子ども・子育て支援金分 (from 令和8年度)
# counts one 均等割 for an insured person aged 18 or over.
#
#   component = min(cap, base × bps / 10_000 + per_capita)
#   base      = max(0, 総所得金額等 − 基礎控除)
class HealthInsuranceEstimator
  def initialize(income_tax_result, include_care: false)
    @it = income_tax_result
    @include_care = include_care
  end

  def calculate
    rules = TaxRules.health(@it.fetch(:year))
    base = [ @it[:total_income] - rules.fetch(:basic_deduction), 0 ].max

    medical = component(base, rules.fetch(:medical))
    support = component(base, rules.fetch(:support))
    care = @include_care ? component(base, rules.fetch(:care)) : 0
    children = component(base, rules.fetch(:children))

    {
      estimated: rules.estimated?,
      rules_year: rules.based_on,
      base: base,
      medical: medical,
      support: support,
      care: care,
      children: children,
      total: medical + support + care + children
    }
  end

  private

  def component(base, params)
    return 0 unless params

    [ base * params[:bps] / 10_000 + params[:per_capita], params[:cap] ].min
  end
end
