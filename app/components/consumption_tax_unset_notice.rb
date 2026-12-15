# frozen_string_literal: true

# Asks for the year's 消費税 method while it is unset, and says which method the figures
# use meanwhile (the cheapest the year allows). Renders nothing once it is set.
class Components::ConsumptionTaxUnsetNotice < Components::Base
  def initialize(fiscal_year:, method:)
    @fiscal_year = fiscal_year
    @method = method
  end

  def view_template
    return unless @fiscal_year.consumption_tax_unset?

    div(id: "consumption-tax-unset", class: "bg-warning-soft border border-warning-line rounded-md p-4 mb-6") do
      p(class: "text-sm text-warning") do
        plain t(".text", consumption_tax: term(:consumption_tax), method: FiscalYear.consumption_tax_method_label(@method))
        plain " "
        a(href: edit_fiscal_year_path(@fiscal_year), class: LINK) { t(".link") }
      end
    end
  end
end
