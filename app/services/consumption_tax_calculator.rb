# frozen_string_literal: true

# A year's 消費税 (税込経理: every amount includes it, at 10%).
#
# The year's settings say how it is settled (FiscalYear#consumption_tax_method); :payable is
# that method's amount, and nothing for a 免税事業者. While the setting is unset, the cheapest
# method the year allows is used, as before there was a setting. :methods compares every
# method the year allows, for reference.
#
#   本則課税   output tax − input tax on purchases with an invoice − the 経過措置 share of the
#              tax on purchases without one (by purchase date). Purchases whose invoice status
#              is unset aren't credited. Can be negative (a refund).
#   簡易課税   output tax × (1 − みなし仕入率 of the year's 事業区分; 第五種 while none is set)
#   2割・3割特例 output tax × 20% or 30%, in the years TaxRules allows them
class ConsumptionTaxCalculator
  # The tax in a tax-included purchase, after 家事按分, per row as the expense list rounds it.
  TAX_IN_PURCHASE = "amount * 10 / 110 * business_ratio / 100"
  ASSUMED_BUSINESS_CLASS = 5 # 第五種事業 (サービス業等), what most freelance work is

  attr_reader :fiscal_year

  def initialize(fiscal_year)
    @fiscal_year = fiscal_year
  end

  def calculate
    rules = TaxRules.national(fiscal_year.year)
    result = { estimated: rules.estimated?, rules_year: rules.based_on }

    total_revenue = fiscal_year.revenues.sum(:amount)
    result[:total_revenue_tax_included] = total_revenue
    result[:output_tax] = total_revenue * TaxRules::STANDARD_RATE / (100 + TaxRules::STANDARD_RATE)

    expenses = fiscal_year.expenses
    result[:input_tax] = expenses.where(invoice_eligible: true).sum(TAX_IN_PURCHASE)
    no_invoice = expenses.where(invoice_eligible: false)
    result[:no_invoice_tax] = no_invoice.sum(TAX_IN_PURCHASE)
    result[:transitional_credit] = TaxRules::TRANSITIONAL_CREDIT.sum do |period, percent|
      no_invoice.where(date: period).sum(TAX_IN_PURCHASE) * percent / 100
    end
    result[:unset_invoice_tax] = expenses.where(invoice_eligible: nil).sum(TAX_IN_PURCHASE)

    result[:business_class] = fiscal_year.simplified_business_class || ASSUMED_BUSINESS_CLASS
    result[:methods] = methods(result)

    chosen = fiscal_year.consumption_tax_method&.to_sym
    result[:chosen] = chosen
    result[:unset] = chosen.nil?
    result[:method] = chosen || result[:methods].min_by { |_, amount| amount }.first
    # What the year owes; a 本則課税 refund counts as nothing to pay.
    result[:payable] = result[:method] == :exempt ? 0 : [ result[:methods].fetch(result[:method]), 0 ].max

    result
  end

  private

  def methods(result)
    output = result[:output_tax]
    deemed = TaxRules::DEEMED_PURCHASE_RATES.fetch(result[:business_class])
    allowed = fiscal_year.consumption_tax_methods

    {
      standard: output - result[:input_tax] - result[:transitional_credit],
      simplified: output * (100 - deemed) / 100
    }.merge(TaxRules::SPECIAL_PERCENT.filter_map { |method, percent| [ method, output * percent / 100 ] if method.in?(allowed) }.to_h)
  end
end
