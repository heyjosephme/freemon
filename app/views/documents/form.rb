# frozen_string_literal: true

# The 請求書 / 領収書 form: details, line items, tax settings. It works
# without JavaScript (blank rows are ignored, saved rows have a 削除 checkbox);
# document_form_controller.js adds rows, keeps the totals current and, on wide
# screens, shows the PDF beside the form as it's typed (documents#preview).
class Views::Documents::Form < Views::Base
  SMALL_INPUT = "block h-8 w-full rounded-md border-0 bg-surface py-1 px-2 text-sm text-ink ring-1 ring-inset ring-line-strong outline-none focus:ring-2 focus:ring-primary"
  SMALL_LABEL = "block text-xs text-muted mb-1"
  LINE_LABELS = { description: "品目", quantity: "数量", unit_price: "単価" }.freeze

  def initialize(document:, clients:, focus_quantity: false)
    @document = document
    @clients = clients
    @focus_quantity = focus_quantity
    @totals = document.totals
  end

  def view_template
    # One column until the controller switches the preview on (data-preview),
    # so without JavaScript, and below xl, it's the form alone.
    div(class: "items-start gap-8 xl:data-[preview=on]:grid xl:data-[preview=on]:grid-cols-2",
        data: { controller: "document-form", document_form_preview_url_value: preview_documents_path }) do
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
      render Card.new(title: "明細 (Line items)") { line_items(f) }
      render Card.new do
        div(class: "mb-4") do
          f.label :notes, "備考 (Notes)", class: LABEL
          f.text_area :notes, rows: 3, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { "書類の下部に印字します。" }
        end
        div(class: "flex gap-3 pt-2") do
          f.submit("下書きを保存", class: Button.classes)
          a(href: @document.persisted? ? document_path(@document) : documents_path, class: Button.classes(variant: :secondary)) { "キャンセル" }
        end
        p(class: "mt-3 text-sm text-muted") { "保存しても下書きのままです。内容を確かめてから発行します。" }
      end

      # Inside the form, so it's within the Stimulus controller's reach.
      template(data: { document_form_target: "template" }) { line_row("NEW_IDX", DocumentLine.new) }
    end
  end

  # The live PDF, sticky while the form scrolls. Two stacked frames: the next
  # PDF loads in the one underneath and is brought to the front once loaded,
  # so the pane never flashes empty. Not shown on narrow screens.
  def preview_pane
    aside(hidden: true, class: "sticky top-6 hidden xl:block", aria_label: "PDFプレビュー", data: { document_form_target: "preview" }) do
      div(class: "relative h-[calc(100vh-3rem)] overflow-hidden rounded-lg border border-line bg-sunken") do
        2.times do
          iframe(title: "PDFプレビュー", class: "absolute inset-0 h-full w-full border-0", style: "visibility: hidden", data: { document_form_target: "frame" })
        end
        p(class: "absolute inset-0 flex items-center justify-center p-8 text-center text-sm text-muted",
          data: { document_form_target: "hint" }) { "プレビューを準備しています…" }
      end
    end
  end

  def details(f)
    div(class: "grid gap-x-6 sm:grid-cols-2") do
      div(class: "mb-4") do
        f.label :client_id, "取引先 (Client)", class: LABEL
        client_select
        errors_for(:client)
        p(class: "mt-1 text-sm text-muted") do
          plain "一覧にない場合は先に"
          a(href: new_client_path, class: LINK) { "取引先を追加" }
          plain "します。"
        end
      end
      field(f, :number, "番号 (Number)", type: :text_field, hint: "種類と年ごとの連番です。変更できます。")
      field(f, :issued_on, "発行日 (Issue date)", type: :date_field, data: { document_form_target: "issuedOn", action: "change->document-form#fillDueDate" })
      field(f, :transacted_on, "取引日 (Transaction date)", type: :date_field, hint: "発行日と違うときだけ入力します。")
      if @document.invoice?
        field(f, :due_on, "支払期限 (Payment due)", type: :date_field, data: { document_form_target: "dueOn" },
          hint: "取引先に支払条件があれば発行日から自動で入ります。")
      end
      field(f, :subject, "件名 (Subject)", type: :text_field, placeholder: "例: ウェブサイト制作 (11月分)")
      field(f, :proviso, "但し書き (Proviso)", type: :text_field, placeholder: "例: ウェブサイト制作費として") if @document.receipt?
    end
  end

  # By hand, so each option can carry its client's 支払条件 for the browser.
  def client_select
    select(name: "document[client_id]", id: "document_client_id", class: "block w-full #{INPUT}",
           data: { document_form_target: "client", action: "change->document-form#fillDueDate" }) do
      option(value: "") { "選択..." }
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
    button(type: "button", class: "mt-1 text-sm #{LINK} cursor-pointer", data: { action: "document-form#addLine" }) { "＋ 行を追加" }
    p(class: "mt-1 text-xs text-muted") { "品目と単価が空欄の行は保存されません。値引きは単価をマイナスにします。" }

    div(class: "mt-6 grid gap-6 border-t border-line pt-4 sm:grid-cols-2") do
      div(class: "space-y-3") do
        toggle(f, :tax_inclusive, "単価は税込 (Prices include tax)", "taxInclusive", "オフなら税抜で入力し、消費税を上乗せします。")
        toggle(f, :withholding, "源泉徴収する (Withholding tax)", "withholding", "税抜金額の10.21%（100万円を超える部分は20.42%）を差し引きます。")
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
            plain "品目"
            input(type: "text", name: name.(:description), value: line.description, class: SMALL_INPUT)
          end
        end
        div(class: "w-20") do
          label(class: SMALL_LABEL) do
            plain "数量"
            input(type: "number", name: name.(:quantity), value: quantity_value(line), min: "0.01", step: "0.01", class: "#{SMALL_INPUT} text-right",
                  autofocus: @focus_quantity && index == 0, data: { field: "quantity", action: update })
          end
        end
        div(class: "w-20") do
          label(class: SMALL_LABEL) do
            plain "単位"
            input(type: "text", name: name.(:unit), value: line.unit, list: "unit-suggestions", placeholder: "時間", class: SMALL_INPUT)
          end
        end
        div(class: "w-32") do
          label(class: SMALL_LABEL) do
            plain "単価"
            input(type: "number", name: name.(:unit_price), value: line.unit_price, step: "1", placeholder: "¥", class: "#{SMALL_INPUT} text-right",
                  data: { field: "unitPrice", action: update })
          end
        end
        div(class: "w-28") do
          label(class: SMALL_LABEL) do
            plain "税率"
            select(name: name.(:tax_rate), class: SMALL_INPUT, data: { field: "taxRate", action: update }) do
              DocumentLine::TAX_RATE_LABELS.each do |key, text|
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
              plain "削除"
            end
          else
            button(type: "button", class: "text-muted hover:text-negative cursor-pointer", aria_label: "この行を削除",
                   data: { action: "document-form#removeLine" }) { "✕" }
          end
        end
      end
      line.errors.each do |error|
        p(class: "mt-1 text-sm text-negative") { "#{LINE_LABELS.fetch(error.attribute, "明細")}: #{error.message}" }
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
      total_row "小計 (税抜)", @totals.subtotal, "subtotal"
      total_row "消費税", @totals.tax, "tax"
      total_row "合計 (税込)", @totals.total, "total"
      total_row "源泉徴収税額", -@totals.withholding_tax, "withholdingTax"
      div(class: "flex justify-between border-t border-line pt-2 text-base font-semibold text-ink") do
        dt { @document.invoice? ? "請求金額" : "領収金額" }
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

  def yen(amount) = "#{"-" if amount.negative?}¥#{ActiveSupport::NumberHelper.number_to_delimited(amount.abs)}"
end
