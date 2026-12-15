# frozen_string_literal: true

class Views::Revenues::Form < Views::Base
  def initialize(fiscal_year:, revenue:, back_path:, return_to: nil)
    @fiscal_year = fiscal_year
    @revenue = revenue
    @back_path = back_path
    @return_to = return_to
  end

  def view_template
    url = @revenue.persisted? ? fiscal_year_revenue_path(@fiscal_year, @revenue) : fiscal_year_revenues_path(@fiscal_year)

    form_with(model: @revenue, url: url, class: "max-w-2xl space-y-6") do |f|
      input(type: "hidden", name: "return_to", value: @return_to) if @return_to
      render Card.new do
        field(f, :client_name, t(".client_name"), type: :text_field)
        field(f, :amount, t(".amount"), type: :number_field, min: 1, placeholder: "¥")
        field(f, :withholding_tax, term(:withholding_tax), type: :number_field, min: 0, placeholder: "¥0",
          hint: t(".withholding_tax_hint"))
        field(f, :date, t("common.date"), type: :date_field)
        receipt_fields(f)

        if Freemon::Demo.enabled?
          p(class: "mb-4 text-sm text-muted") { t(".no_files_in_demo") }
        else
          div(class: "mb-4") do
            f.label :invoices, t(".invoices"), class: LABEL
            f.file_field :invoices, multiple: true, accept: ".pdf,.png,.jpg,.jpeg",
              class: "block w-full text-sm text-muted file:mr-4 file:py-2 file:px-4 file:rounded-md file:border-0 file:text-sm file:font-medium file:cursor-pointer file:bg-primary-soft file:text-primary hover:file:bg-primary-line"
            p(class: "mt-1 text-sm text-muted") { t(".file_types") }
          end

          render AttachedFiles.new(attachments: @revenue.invoices, field_name: "revenue[invoices][]",
                                   file_path: ->(invoice) { fiscal_year_revenue_invoice_path(@fiscal_year, @revenue, invoice) })
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@revenue.persisted? ? t("common.update") : t("common.register"),
            class: Button.classes)
          a(href: @back_path,
            class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end

  private

  # 入金: ticked, the sale has been paid, on the day given (blank: the day of
  # the sale) into the account chosen. Unticked, it stays in 売掛金.
  def receipt_fields(f)
    fieldset(id: "receipt-fields", class: "mb-4 rounded-md border border-line p-4") do
      legend(class: "px-1 text-sm font-medium text-ink") { term(:payment_received) }
      div(class: "mb-3 flex items-center gap-2") do
        f.check_box :marked_received, { checked: received?, class: CHECKBOX }
        f.label :marked_received, t(".received"), class: "text-sm text-ink"
      end
      p(class: "mb-3 text-sm text-muted") { t(".received_hint", receivable: term(:accounts_receivable)) }
      field(f, :received_on, t(".received_on"), type: :date_field, hint: t(".received_on_hint"))
      div do
        f.label :deposit_account_id, t(".deposit_account"), class: LABEL
        f.select :deposit_account_id, deposit_choices, {}, class: input_classes
        @revenue.errors[:deposit_account].each do |error|
          p(class: "mt-1 text-sm text-negative") { error }
        end
      end
    end
  end

  # What the form was sent with, else whether the sale has been received.
  def received? = @revenue.marked_received.nil? ? @revenue.received? : @revenue.marked_received

  def deposit_choices
    account = @revenue.deposit_account
    @fiscal_year.book.deposit_choices(current: account, plain: @revenue.persisted? && account.nil? ? true : :auto)
  end

  def field(f, attr, label, type:, hint: nil, **opts)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.send(type, attr, class: input_classes, **opts)
      p(class: "mt-1 text-sm text-muted") { hint } if hint
      @revenue.errors[attr].each do |error|
        p(class: "mt-1 text-sm text-negative") { error }
      end
    end
  end

  def input_classes
    "block w-full #{INPUT}"
  end
end
