# frozen_string_literal: true

# Says which of a page's figures are worked out by the rules of another year, because
# this year's aren't in TaxRules yet (or are before its first year). Each argument is a
# calculator's result hash, or nil: national (IncomeTaxCalculator or ConsumptionTaxCalculator),
# resident (ResidentTaxEstimator), health (HealthInsuranceEstimator). Renders nothing
# when none is estimated.
class Components::EstimatedRulesNotice < Components::Base
  def initialize(national: nil, resident: nil, health: nil)
    @national = national
    @resident = resident
    @health = health
  end

  def view_template
    return if parts.empty?

    div(id: "estimated-rules", class: "bg-info-soft border border-info-line rounded-md p-4 mb-6") do
      p(class: "text-sm text-info") { t(".text", parts: parts.join(t(".separator"))) }
    end
  end

  private

  def parts
    @parts ||= [
      (t(".national", income_tax: term(:income_tax), consumption_tax: term(:consumption_tax), year: @national[:rules_year]) if @national&.dig(:estimated)),
      (t(".resident", resident_tax: term(:resident_tax), year: @resident[:rules_year]) if @resident&.dig(:estimated)),
      (t(".health", health_insurance: term(:national_health_insurance), year: @health[:rules_year]) if @health&.dig(:estimated))
    ].compact
  end
end
