# frozen_string_literal: true

class Views::FiscalYears::Form < Views::Base
  def initialize(fiscal_year:)
    @fiscal_year = fiscal_year
  end

  def view_template
    form_with(model: @fiscal_year, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        div(class: "mb-4") do
          f.label :year, t(".year"), class: LABEL
          f.number_field :year, min: 2020, max: 2099, class: input_classes,
            placeholder: t(".year_example")
          errors_for(:year)
        end

        div(class: "mb-4") do
          f.label :filing_type, t(".filing_type"), class: "block text-sm font-medium text-ink mb-3"
          div(class: "space-y-2") do
            filing_type_radio(f, "blue_65", t(".filing_type_notes.blue_65"))
            filing_type_radio(f, "blue_10", t(".filing_type_notes.blue_10"))
            filing_type_radio(f, "white", t(".filing_type_notes.white"))
          end
          errors_for(:filing_type)
        end

        div(class: "mb-4") do
          f.label :consumption_tax_timing, t(".consumption_tax_timing"), class: LABEL
          f.select :consumption_tax_timing, FiscalYear.enum_choices(:consumption_tax_timing), {}, class: input_classes
          p(class: "mt-1 text-sm text-muted") { t(".consumption_tax_timing_hint") }
          errors_for(:consumption_tax_timing)
        end

        div(class: "mb-6") do
          f.label :business_profit_target, t(".business_profit_target"), class: LABEL
          f.number_field :business_profit_target, min: 1, step: 1, class: input_classes, placeholder: t(".business_profit_target_example")
          p(class: "mt-1 text-sm text-muted") { t(".business_profit_target_hint") }
          errors_for(:business_profit_target)
        end

        div(class: "flex gap-3") do
          f.submit(@fiscal_year.persisted? ? t("common.update") : t("common.create"),
            class: Button.classes)
          a(href: @fiscal_year.persisted? ? fiscal_year_path(@fiscal_year) : fiscal_years_path,
            class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end

  private

  def filing_type_radio(f, value, description)
    div(class: "flex items-start") do
      f.radio_button :filing_type, value,
        class: "mt-1 h-4 w-4 accent-primary"
      label(class: "ml-3") do
        span(class: "block text-sm font-medium text-ink") { FiscalYear.enum_label(:filing_type, value) }
        span(class: "block text-sm text-muted") { description }
      end
    end
  end

  def errors_for(field)
    @fiscal_year.errors[field].each do |error|
      p(class: "mt-1 text-sm text-negative") { error }
    end
  end

  def input_classes
    "block w-full #{INPUT}"
  end
end
