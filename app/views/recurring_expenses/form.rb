# frozen_string_literal: true

class Views::RecurringExpenses::Form < Views::Base
  def initialize(recurring_expense:)
    @recurring_expense = recurring_expense
  end

  def view_template
    form_with(model: @recurring_expense, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        field(f, :description, t("common.description"), type: :text_field, placeholder: t(".description_example"))
        field(f, :payee, term(:payee), type: :text_field, maxlength: Expense::PAYEE_LENGTH, list: PayeeSuggestions::ID,
          autocomplete: "off", hint: t(".payee_hint"))
        render PayeeSuggestions.new(book: @recurring_expense.book)
        field(f, :amount, t(".amount"), type: :number_field, min: 1, placeholder: "¥",
          hint: t(".amount_hint"))
        select_field(f, :category, t("common.category"), Expense.category_choices)
        field(f, :business_ratio, term(:business_use_ratio), type: :number_field, min: 1, max: 100,
          hint: t(".business_ratio_hint"))
        # A select rather than a checkbox so the status can stay unset: "" saves nil.
        select_field(f, :invoice_eligible, term(:invoice_system), [ [ t(".invoice_unset"), "" ], [ t(".invoice_yes"), true ], [ t(".invoice_no"), false ] ],
          hint: t(".invoice_hint"))
        select_field(f, :purchase_channel, t(".purchase_channel"), Expense.enum_choices(:purchase_channel),
          hint: t(".purchase_channel_hint"))
        # Blank follows the book's default bank account, whatever it is when a bill is recorded.
        select_field(f, :payment_account_id, term(:payment_source),
          [ [ t(".payment_source_default"), "" ], *@recurring_expense.book.payment_source_choices(current: @recurring_expense.payment_account, plain: false) ],
          hint: t(".payment_source_hint"), errors: :payment_account)
        select_field(f, :interval_months, t(".interval"), RecurringExpense.interval_choices,
          hint: t(".interval_hint"))
        field(f, :starts_on, t(".starts_on"), type: :date_field,
          hint: t(".starts_on_hint"))
        field(f, :ends_on, t(".ends_on"), type: :date_field, hint: t(".ends_on_hint"))
        skipped_months if @recurring_expense.skipped_months.any?

        div(class: "flex gap-3 pt-4") do
          f.submit(@recurring_expense.persisted? ? t("common.update") : t("common.add"),
            class: Button.classes)
          a(href: recurring_expenses_path,
            class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end

  private

  # Kept while checked, like AttachedFiles: unchecking a month puts it back on the dashboard.
  # The blank value submits the list even with every box unchecked.
  def skipped_months
    fieldset(class: "mb-4") do
      legend(class: LABEL) { t(".skipped_months") }
      input(type: "hidden", name: "recurring_expense[skipped_months][]", value: "")
      div(class: "flex flex-wrap gap-x-4 gap-y-1") do
        @recurring_expense.skipped_months.each do |month|
          date = Date.iso8601(month)
          label(class: "inline-flex items-center gap-1.5 text-sm text-ink") do
            input(type: "checkbox", name: "recurring_expense[skipped_months][]", value: month, checked: true,
                  class: CHECKBOX)
            plain l(date, format: :year_month)
          end
        end
      end
      p(class: "mt-1 text-sm text-muted") { t(".skipped_months_hint") }
    end
  end

  def field(f, attr, label, type:, hint: nil, **opts)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.send(type, attr, class: input_classes, **opts)
      field_notes(attr, hint)
    end
  end

  def select_field(f, attr, label, choices, hint: nil, errors: attr)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.select attr, choices, {}, class: input_classes
      field_notes(errors, hint)
    end
  end

  def field_notes(attr, hint)
    p(class: "mt-1 text-sm text-muted") { hint } if hint
    @recurring_expense.errors[attr].each do |error|
      p(class: "mt-1 text-sm text-negative") { error }
    end
  end

  def input_classes
    "block w-full #{INPUT}"
  end
end
