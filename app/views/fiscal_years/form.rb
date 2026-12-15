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

        tax_return_settings(f)
        consumption_tax_settings(f)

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

        opening_balances_link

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

  # 期首残高 are entered once, for the book's earliest year; later years carry over.
  def opening_balances_link
    return unless @fiscal_year.persisted?

    div(id: "opening-balances-link", class: "mb-6 rounded-md border border-line p-4") do
      h3(class: "text-sm font-medium text-ink") { term(:opening_balance) }
      if @fiscal_year.earliest?
        p(class: "mt-1 text-sm text-muted") { t(".opening_balances_hint") }
        p(class: "mt-2 text-sm") { a(href: fiscal_year_opening_balances_path(@fiscal_year), class: LINK) { t(".opening_balances_link") } }
      else
        p(class: "mt-1 text-sm text-muted") { t(".opening_balances_carried_over") }
      end
    end
  end

  # 申告: 青色 or 白色, and for 青色 the two things its 特別控除 depends on. The amount they
  # give this year is shown under them (TaxRules).
  def tax_return_settings(f)
    fieldset(id: "tax-return-settings", class: "mb-6") do
      legend(class: "block text-sm font-medium text-ink mb-3") { t(".tax_return") }
      div(class: "space-y-2") do
        choice(f, :blue_return, true, term(:blue_return), t(".blue_return_note"))
        choice(f, :blue_return, false, term(:white_return), t(".white_return_note"))
      end

      h3(class: "mt-4 mb-2 text-sm font-medium text-ink") { t(".bookkeeping") }
      div(class: "space-y-2") do
        choice(f, :bookkeeping, "double_entry", term(:double_entry_bookkeeping), t(".bookkeeping_notes.double_entry"))
        choice(f, :bookkeeping, "simplified", term(:simplified_bookkeeping), t(".bookkeeping_notes.simplified"))
      end

      h3(class: "mt-4 mb-2 text-sm font-medium text-ink") { t(".submission") }
      div(class: "space-y-2") do
        %w[e_tax paper].each do |value|
          choice(f, :submission, value, FiscalYear.enum_label(:submission, value), t(".submission_notes.#{value}"))
        end
      end

      if @fiscal_year.year
        p(id: "blue-deduction", class: "mt-3 text-sm text-muted") do
          if @fiscal_year.blue?
            plain t(".blue_deduction", deduction: term(:blue_return_special_deduction), amount: yen(@fiscal_year.blue_deduction_limit))
          else
            plain t(".no_blue_deduction", deduction: term(:blue_return_special_deduction))
          end
          plain " #{t(".blue_deduction_tier_not_offered")}" if TaxRules.national(@fiscal_year.year).fetch(:blue_deduction_tier_not_offered)
        end
      end
    end
  end

  # 消費税: how it is settled, offering only what the year allows (TaxRules). Each choice says
  # what it needs; the app doesn't check whether the owner qualifies.
  def consumption_tax_settings(f)
    fieldset(id: "consumption-tax-settings", class: "mb-6") do
      legend(class: "block text-sm font-medium text-ink mb-3") { t(".consumption_tax_method", consumption_tax: term(:consumption_tax)) }
      if @fiscal_year.consumption_tax_unset?
        p(class: "mb-3 text-sm text-warning") { t(".consumption_tax_unset") }
      end
      div(class: "space-y-2") do
        @fiscal_year.consumption_tax_methods.each do |method|
          choice(f, :consumption_tax_method, method.to_s, FiscalYear.consumption_tax_method_label(method),
                 t(".consumption_tax_method_notes.#{method}"))
        end
      end
      errors_for(:consumption_tax_method)

      div(class: "mt-4") do
        f.label :simplified_business_class, t(".simplified_business_class", business_category: term(:business_category)), class: LABEL
        f.select :simplified_business_class, FiscalYear::BUSINESS_CLASSES.map { |n| [ FiscalYear.business_class_label(n), n ] },
          { include_blank: true }, class: input_classes
        p(class: "mt-1 text-sm text-muted") { t(".simplified_business_class_hint", simplified_taxation: term(:simplified_taxation)) }
        errors_for(:simplified_business_class)
      end
    end
  end

  def choice(f, attribute, value, label_text, description)
    div(class: "flex items-start") do
      f.radio_button attribute, value, class: "mt-1 h-4 w-4 accent-primary"
      label(for: "fiscal_year_#{attribute}_#{value}", class: "ml-3") do
        span(class: "block text-sm font-medium text-ink") { label_text }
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
