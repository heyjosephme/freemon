# frozen_string_literal: true

class Views::Expenses::Form < Views::Base
  def initialize(fiscal_year:, expense:, back_path:, return_to: nil, list_params: {})
    @fiscal_year = fiscal_year
    @expense = expense
    @back_path = back_path
    @return_to = return_to
    @list_params = list_params
  end

  def view_template
    url = @expense.persisted? ? fiscal_year_expense_path(@fiscal_year, @expense) : fiscal_year_expenses_path(@fiscal_year)

    form_with(model: @expense, url: url, class: "max-w-2xl space-y-6") do |f|
      input(type: "hidden", name: "return_to", value: @return_to) if @return_to
      # The list's filters, so saving goes back to the list as it was. The name as a
      # string: Phlex writes a symbol with dashes (amount-min).
      @list_params.each { |name, value| input(type: "hidden", name: name.to_s, value: value) }
      render Card.new do
        field(f, :description, t("common.description"), type: :text_field, placeholder: t(".description_example"))
        field(f, :payee, term(:payee), type: :text_field, maxlength: Expense::PAYEE_LENGTH, list: PayeeSuggestions::ID,
          autocomplete: "off", hint: t(".payee_hint"))
        render PayeeSuggestions.new(book: @fiscal_year.book)
        field(f, :amount, t(".amount"), type: :number_field, min: 1, placeholder: "¥")
        field(f, :date, t("common.date"), type: :date_field)

        div(class: "mb-4") do
          f.label :category, t("common.category"), class: LABEL
          f.select :category, Expense.category_choices, {}, class: input_classes
          @expense.errors[:category].each do |error|
            p(class: "mt-1 text-sm text-negative") { error }
          end
        end

        div(class: "mb-4") do
          f.label :payment_account_id, term(:payment_source), class: LABEL
          # A blank value is the plain 普通預金: what an expense from before 支払元 has.
          f.select :payment_account_id, payment_sources, {}, class: input_classes
          p(class: "mt-1 text-sm text-muted") { t(".payment_source_hint") }
          @expense.errors[:payment_account].each do |error|
            p(class: "mt-1 text-sm text-negative") { error }
          end
        end

        asset_fields(f)

        field(f, :business_ratio, term(:business_use_ratio), type: :number_field, min: 1, max: 100,
          hint: t(".business_ratio_hint"))

        div(class: "mb-4") do
          f.label :invoice_eligible, term(:invoice_system), class: LABEL
          # A select rather than a checkbox so the status can stay unset: "" saves nil.
          f.select :invoice_eligible, [ [ t(".invoice_unset"), "" ], [ t(".invoice_yes"), true ], [ t(".invoice_no"), false ] ], {}, class: input_classes
          p(class: "mt-1 text-sm text-muted") { t(".invoice_hint") }
        end

        div(class: "mb-4") do
          f.label :purchase_channel, t(".purchase_channel"), class: LABEL
          f.select :purchase_channel, Expense.enum_choices(:purchase_channel), {}, class: input_classes
          p(class: "mt-1 text-sm text-muted") { t(".purchase_channel_hint") }
        end

        if Freemon::Demo.enabled?
          p(class: "mb-4 text-sm text-muted") { t(".no_files_in_demo") }
        else
          div(class: "mb-4") do
            f.label :receipts, t(".receipts"), class: LABEL
            f.file_field :receipts, multiple: true, accept: ".pdf,.png,.jpg,.jpeg",
              class: "block w-full text-sm text-muted file:mr-4 file:py-2 file:px-4 file:rounded-md file:border-0 file:text-sm file:font-medium file:cursor-pointer file:bg-primary-soft file:text-primary hover:file:bg-primary-line"
            p(class: "mt-1 text-sm text-muted") { t(".file_types") }
          end

          render AttachedFiles.new(attachments: @expense.receipts, field_name: "expense[receipts][]",
                                   file_path: ->(receipt) { fiscal_year_expense_receipt_path(@fiscal_year, @expense, receipt) })
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@expense.persisted? ? t("common.update") : t("common.register"),
            class: Button.classes)
          a(href: @back_path,
            class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end

  private

  def payment_sources
    account = @expense.payment_account
    @fiscal_year.book.payment_source_choices(current: account, plain: account.nil? ? true : :auto)
  end

  # 区分, plus the 設備・資産 fields, which only show while 区分 is 設備・資産.
  def asset_fields(f)
    div(class: "mb-4", data: { controller: "asset-fields" }) do
      f.label :kind, t(".kind"), class: LABEL
      f.select :kind, Expense.enum_choices(:kind), {},
        class: input_classes, data: { asset_fields_target: "kind", action: "asset-fields#toggle" }
      p(class: "mt-1 text-sm text-muted") { t(".kind_hint") }

      fieldset(class: "mt-3 rounded-md border border-line p-4", data: { asset_fields_target: "fields" }) do
        legend(class: "px-1 text-sm font-medium text-ink") { t(".asset_legend") }
        div(class: "mb-4") do
          f.label :accounting_method, t(".accounting_method"), class: LABEL
          f.select :accounting_method, [ [ t(".accounting_method_auto"), "" ], *Expense.enum_choices(:accounting_method) ], {},
            class: input_classes
          p(class: "mt-1 text-sm text-muted") { t(".accounting_method_hint") }
          @expense.errors[:accounting_method].each do |error|
            p(class: "mt-1 text-sm text-negative") { error }
          end
        end
        field(f, :useful_life, term(:useful_life), type: :number_field, min: 2, max: 50,
          hint: t(".useful_life_hint"))
      end
    end
  end

  def field(f, attr, label, type:, hint: nil, **opts)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.send(type, attr, class: input_classes, **opts)
      if hint
        p(class: "mt-1 text-sm text-muted") { hint }
      end
      @expense.errors[attr].each do |error|
        p(class: "mt-1 text-sm text-negative") { error }
      end
    end
  end

  def input_classes
    "block w-full #{INPUT}"
  end
end
