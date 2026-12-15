# frozen_string_literal: true

# The 請求書 / 領収書 form: details, line items, tax settings. It works
# without JavaScript (blank rows are ignored, saved rows have a 削除 checkbox);
# document_form_controller.js adds rows, keeps the totals current and, on wide
# screens, shows the PDF beside the form as it's typed (documents#preview).
class Views::Documents::Form < Views::Base
  SMALL_INPUT = "block h-8 w-full rounded-md border-0 bg-surface py-1 px-2 text-sm text-ink ring-1 ring-inset ring-line-strong outline-none focus:ring-2 focus:ring-primary"
  SMALL_LABEL = "block text-xs text-muted mb-1"
  # The fields a line's mistake is named after; any other is the 明細's.
  LINE_FIELDS = %i[description quantity unit_price].freeze

  # `addresses` and `bank_accounts` are the book's, default first.
  def initialize(document:, clients:, addresses:, bank_accounts:, focus_quantity: false)
    @document = document
    @clients = clients
    @addresses = addresses
    @bank_accounts = bank_accounts
    @focus_quantity = focus_quantity
    @totals = document.totals
  end

  def view_template
    # One column until the controller switches the preview on (data-preview),
    # so without JavaScript, and below xl, it's the form alone.
    div(class: "items-start gap-8 xl:data-[preview=on]:grid xl:data-[preview=on]:grid-cols-2",
        data: { controller: "document-form", document_form_preview_url_value: preview_documents_path,
                document_form_preview_failed_value: t(".preview_failed"),
                document_form_tax_rates_value: DocumentLine::RATES.to_json,
                document_form_withholding_value: { threshold: TaxRules::WITHHOLDING_THRESHOLD, basisPoints: TaxRules::WITHHOLDING_BASIS_POINTS,
                                                   upperBasisPoints: TaxRules::WITHHOLDING_UPPER_BASIS_POINTS }.to_json }) do
      document_form
      preview_pane
    end
  end

  private

  def document_form
    form_with(model: @document, class: "@container min-w-0 max-w-4xl space-y-6",
              data: { document_form_target: "form", action: "input->document-form#schedulePreview change->document-form#schedulePreview" }) do |f|
      f.hidden_field :kind
      f.hidden_field :source_document_id

      @document.errors[:base].each { |error| p(class: "text-sm text-negative") { error } }

      render Card.new { details(f) }
      render Card.new(title: t(".line_items")) { line_items(f) }
      render Card.new do
        div(class: "mb-4") do
          f.label :notes, t(".notes"), class: LABEL
          f.text_area :notes, rows: 3, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { t(".notes_hint") }
        end
        div(class: "flex gap-3 pt-2") do
          f.submit(t(".save_draft"), class: Button.classes)
          a(href: @document.persisted? ? document_path(@document) : documents_path, class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
        p(class: "mt-3 text-sm text-muted") { t(".draft_note") }
      end

      # Inside the form, so it's within the Stimulus controller's reach.
      template(data: { document_form_target: "template" }) { line_row("NEW_IDX", DocumentLine.new) }
    end
  end

  # The live PDF, sticky while the form scrolls. Two stacked frames: the next
  # PDF loads in the one underneath and is brought to the front once loaded,
  # so the pane never flashes empty. Not shown on narrow screens.
  def preview_pane
    aside(hidden: true, class: "sticky top-6 hidden xl:block", aria_label: t(".preview_label"), data: { document_form_target: "preview" }) do
      div(class: "relative h-[calc(100vh-3rem)] overflow-hidden rounded-lg border border-line bg-sunken") do
        2.times do
          iframe(title: t(".preview_label"), class: "absolute inset-0 h-full w-full border-0", style: "visibility: hidden", data: { document_form_target: "frame" })
        end
        p(class: "absolute inset-0 flex items-center justify-center p-8 text-center text-sm text-muted",
          data: { document_form_target: "hint" }) { t(".preview_preparing") }
      end
    end
  end

  def details(f)
    div(class: "grid gap-x-6 sm:grid-cols-2") do
      div(class: "mb-4") do
        f.label :client_id, t("common.client"), class: LABEL
        client_select
        errors_for(:client)
        p(class: "mt-1 text-sm text-muted") do
          plain t(".add_client.before")
          a(href: new_client_path, class: LINK) { t(".add_client.link") }
          plain t(".add_client.after")
        end
      end
      field(f, :number, t(".number"), type: :text_field, hint: t(".number_hint"))
      field(f, :issued_on, t(".issued_on"), type: :date_field, data: { document_form_target: "issuedOn", action: "change->document-form#fillDueDate" })
      field(f, :transacted_on, t(".transacted_on"), type: :date_field, hint: t(".transacted_on_hint"))
      if @document.invoice?
        field(f, :due_on, t(".due_on"), type: :date_field, data: { document_form_target: "dueOn" },
          hint: t(".due_on_hint"))
      end
      field(f, :subject, t(".subject"), type: :text_field, placeholder: t(".subject_example"))
      field(f, :proviso, term(:proviso), type: :text_field, placeholder: t(".proviso_example")) if @document.receipt?
      issuer_choice(f, :business_address_id, t(".business_address"), @addresses, @document.chosen_address)
      issuer_choice(f, :bank_account_id, t(".bank_account"), @bank_accounts, @document.chosen_bank_account) if @document.invoice?
    end
  end

  # Which of the book's addresses, or bank accounts, this document prints:
  # the one it has, else the book's default. With none saved there is nothing
  # to choose, only where to add one.
  def issuer_choice(f, attr, label, records, chosen)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      if records.any?
        f.select attr, records.map { |record| [ record.display_name, record.id ] }, { selected: chosen&.id }, class: "block w-full #{INPUT}"
        errors_for(attr.to_s.delete_suffix("_id").to_sym)
      else
        p(class: "text-sm text-muted") do
          plain t(".none_saved.before")
          a(href: business_profile_path, class: LINK) { t(".none_saved.link") }
          plain t(".none_saved.after")
        end
      end
    end
  end

  # By hand, so each option can carry its client's 支払条件 for the browser.
  def client_select
    select(name: "document[client_id]", id: "document_client_id", class: "block w-full #{INPUT}",
           data: { document_form_target: "client", action: "change->document-form#fillDueDate" }) do
      option(value: "") { t("common.choose") }
      @clients.each do |client|
        option(value: client.id, selected: client.id == @document.client_id, data: { payment_terms: client.payment_terms }) { client.name }
      end
    end
  end

  def line_items(f)
    datalist(id: "unit-suggestions") { DocumentLine::UNIT_SUGGESTIONS.each { |unit| option(value: unit) } }
    div(data: { document_form_target: "lines" }) do
      @document.lines.each_with_index { |line, index| line_row(index, line) }
    end
    button(type: "button", class: "mt-1 text-sm #{LINK} cursor-pointer", data: { action: "document-form#addLine" }) { t(".add_line") }
    p(class: "mt-1 text-xs text-muted") { t(".lines_hint") }

    div(class: "mt-6 grid gap-6 border-t border-line pt-4 sm:grid-cols-2") do
      div(class: "space-y-3") do
        toggle(f, :tax_inclusive, t(".tax_inclusive"), "taxInclusive", t(".tax_inclusive_hint"))
        toggle(f, :withholding, t(".withholding"), "withholding", t(".withholding_hint", rate: basis_points(TaxRules::WITHHOLDING_BASIS_POINTS),
      upper_rate: basis_points(TaxRules::WITHHOLDING_UPPER_BASIS_POINTS), threshold: yen(TaxRules::WITHHOLDING_THRESHOLD)))
      end
      totals
    end
  end

  # One line's inputs, named by hand so saved rows, blank rows and the
  # <template> row that JavaScript copies are all the same markup.
  def line_row(index, line)
    name = ->(attr) { "document[lines_attributes][#{index}][#{attr}]" }
    update = "input->document-form#update change->document-form#update"

    div(class: "line-fields mb-3") do
      input(type: "hidden", name: name.(:id), value: line.id) if line.persisted?
      # Where the form is narrow (beside the preview), 品目 takes a line of its
      # own and the numbers sit under it; from @3xl it's all one row.
      div(class: "flex flex-wrap items-end gap-3") do
        div(class: "min-w-0 flex-1 basis-full @3xl:basis-56") do
          label(class: SMALL_LABEL) do
            plain t(".line.description")
            input(type: "text", name: name.(:description), value: line.description, class: SMALL_INPUT)
          end
        end
        div(class: "w-20") do
          label(class: SMALL_LABEL) do
            plain t(".line.quantity")
            input(type: "number", name: name.(:quantity), value: quantity_value(line), min: "0.01", step: "0.01", class: "#{SMALL_INPUT} text-right",
                  autofocus: @focus_quantity && index == 0, data: { field: "quantity", action: update })
          end
        end
        div(class: "w-20") do
          label(class: SMALL_LABEL) do
            plain t(".line.unit")
            input(type: "text", name: name.(:unit), value: line.unit, list: "unit-suggestions", placeholder: t(".unit_example"), class: SMALL_INPUT)
          end
        end
        div(class: "w-32") do
          label(class: SMALL_LABEL) do
            plain t(".line.unit_price")
            input(type: "number", name: name.(:unit_price), value: line.unit_price, step: "1", placeholder: "¥", class: "#{SMALL_INPUT} text-right",
                  data: { field: "unitPrice", action: update })
          end
        end
        div(class: "w-28") do
          label(class: SMALL_LABEL) do
            plain t(".line.tax_rate")
            select(name: name.(:tax_rate), class: SMALL_INPUT, data: { field: "taxRate", action: update }) do
              DocumentLine.enum_choices(:tax_rate).each do |text, key|
                option(value: key, selected: line.tax_rate == key) { text }
              end
            end
          end
        end
        div(class: "w-14 pb-1 text-sm") do
          if line.persisted?
            label(class: "inline-flex items-center gap-1 text-muted") do
              input(type: "checkbox", name: name.(:_destroy), value: "1", checked: line.marked_for_destruction?, class: CHECKBOX,
                    data: { field: "destroy", action: update })
              plain t("common.delete")
            end
          else
            button(type: "button", class: "text-muted hover:text-negative cursor-pointer", aria_label: t(".remove_line"),
                   data: { action: "document-form#removeLine" }) { "✕" }
          end
        end
      end
      line.errors.each do |error|
        field_name = LINE_FIELDS.include?(error.attribute) ? t(".line.#{error.attribute}") : t(".line_items")
        p(class: "mt-1 text-sm text-negative") { "#{field_name}: #{error.message}" }
      end
    end
  end

  def toggle(f, attr, text, target, hint)
    div do
      label(class: "inline-flex items-center gap-2 text-sm text-ink") do
        f.check_box attr, class: CHECKBOX, data: { document_form_target: target, action: "document-form#update" }
        plain text
      end
      p(class: "ml-6 text-xs text-muted") { hint }
    end
  end

  # As of the last save; JavaScript recalculates as the lines change.
  def totals
    dl(class: "space-y-1 text-sm tabular-nums") do
      total_row t(".subtotal"), @totals.subtotal, "subtotal"
      total_row term(:consumption_tax), @totals.tax, "tax"
      total_row t(".total"), @totals.total, "total"
      total_row term(:withholding_tax), -@totals.withholding_tax, "withholdingTax"
      div(class: "flex justify-between border-t border-line pt-2 text-base font-semibold text-ink") do
        dt { t(".amount_due.#{@document.kind}") }
        dd(data: { document_form_target: "due" }) { yen(@totals.amount_due) }
      end
    end
  end

  def total_row(label, amount, target)
    div(class: "flex justify-between text-muted") do
      dt { label }
      dd(data: { document_form_target: target }) { yen(amount) }
    end
  end

  def field(f, attr, label, type:, hint: nil, **opts)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.send(type, attr, class: "block w-full #{INPUT}", **opts)
      p(class: "mt-1 text-sm text-muted") { hint } if hint
      errors_for(attr)
    end
  end

  def errors_for(attr)
    @document.errors[attr].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
  end

  # 1 rather than 1.0, 1.5 as it is.
  def quantity_value(line)
    line.quantity && ActiveSupport::NumberHelper.number_to_rounded(line.quantity, precision: 2, strip_insignificant_zeros: true)
  end
end
