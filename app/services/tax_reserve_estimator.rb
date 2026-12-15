# frozen_string_literal: true

# Estimates how much cash a freelancer should set aside for the taxes and
# public charges that come due AFTER the fiscal year ends: income tax,
# consumption tax (the year's method, or the cheapest one while it is unset), and
# the 住民税 / 国保 estimates.
#
# This bridges cashflow and tax: the headline figure (and "% of each invoice")
# tells the user what to reserve so a spring tax bill isn't a surprise.
class TaxReserveEstimator
  # What each is called and when it falls due are in config/locales
  # (services.tax_reserve_estimator.…), in the language being read.
  Component = Data.define(:key, :label, :amount, :timing) do
    def self.for(key, amount)
      new(key:, amount:, label: I18n.t("services.tax_reserve_estimator.#{key}.label"), timing: I18n.t("services.tax_reserve_estimator.#{key}.timing"))
    end
  end

  def initialize(fiscal_year, include_care: false)
    @fiscal_year = fiscal_year
    @include_care = include_care
  end

  def calculate
    income_tax = IncomeTaxCalculator.new(@fiscal_year).calculate
    consumption_tax = ConsumptionTaxCalculator.new(@fiscal_year).calculate
    resident = ResidentTaxEstimator.new(income_tax).calculate
    health = HealthInsuranceEstimator.new(income_tax, include_care: @include_care).calculate

    components = [
      Component.for(:income_tax, clamp(income_tax[:final_tax])),
      Component.for(:consumption_tax, consumption_tax[:payable]),
      Component.for(:resident_tax, resident[:total]),
      Component.for(:health_insurance, health[:total])
    ]

    total = components.sum(&:amount)
    revenue = @fiscal_year.total_revenue

    {
      components: components,
      total: total,
      revenue: revenue,
      reserve_rate: revenue.positive? ? (total * 100.0 / revenue).round(1) : 0.0,
      monthly: total / 12,
      consumption_method: consumption_tax[:method],
      consumption_unset: consumption_tax[:unset],
      estimated: [ income_tax, resident, health ].any? { |detail| detail[:estimated] },
      income_tax_detail: income_tax,
      resident_detail: resident,
      health_detail: health
    }
  end

  private

  def clamp(amount)
    [ amount, 0 ].max
  end
end
