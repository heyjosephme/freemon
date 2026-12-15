# frozen_string_literal: true

# One 請求書 or 領収書: what it says, and what can be done with it. A draft
# can be edited, issued or deleted; an issued one has its PDF, 売上として登録
# (請求書), 領収書を作成 and 無効にする.
class Views::Documents::Show < Views::Base
  TH = "px-4 py-2 text-left text-xs font-medium text-muted uppercase tracking-wider"
  TD = "px-4 py-2 text-sm tabular-nums text-ink"

  def initialize(document:)
    @document = document
    @totals = document.totals
    @recipient = document.recipient
    @issuer = document.issuer
  end

  def view_template
    render PageHeader.new(title: "#{@document.kind_label} #{@document.number}", back_path: documents_path) do
      render DocumentStatus.new(document: @document)
    end

    div(class: "max-w-4xl space-y-6") do
      actions
      render(Card.new { details })
      render(Card.new(title: t(".line_items")) { lines })
      related if @document.source_document || @document.receipts.any?
    end
  end

  private

  def actions
    div(id: "document-actions", class: "flex flex-wrap items-center gap-3") do
      if @document.draft?
        render Button.new(href: edit_document_path(@document), variant: :secondary) { t("common.edit") }
        a(href: pdf_document_path(@document), target: "_blank", rel: "noopener", class: Button.classes(variant: :secondary)) { t(".preview_pdf") }
        button_to t(".issue"), issue_document_path(@document), class: Button.classes,
          data: { turbo_confirm: t(".issue_confirm.#{@document.kind}", number: @document.number) }
        copy_button
        button_to t("common.delete"), document_path(@document), method: :delete, class: Button.classes(variant: :ghost),
          data: { turbo_confirm: t(".delete_confirm", number: @document.number) }
      else
        a(href: pdf_document_path(@document), target: "_blank", rel: "noopener", class: Button.classes) { t(".open_pdf") }
        revenue_action if @document.invoice?
        if @document.invoice? && @document.issued?
          render Button.new(href: new_document_path(from_document: @document.id), variant: :secondary) { t(".create_receipt") }
        end
        copy_button
        if @document.issued? && @document.revenue.nil?
          button_to t(".void"), void_document_path(@document), class: Button.classes(variant: :ghost),
            data: { turbo_confirm: t(".void_confirm", number: @document.number) }
        end
      end
    end
    p(class: "text-sm text-muted") { status_note }
  end

  # 複製: next month's copy as a new draft, whatever this one's status.
  def copy_button
    render Button.new(href: new_document_path(copy_from: @document.id), variant: :secondary, title: t(".copy_title")) { t(".copy") }
  end

  # 売上として登録 until it's registered, then a link to that Revenue instead.
  def revenue_action
    if (revenue = @document.revenue)
      a(href: edit_fiscal_year_revenue_path(revenue.fiscal_year, revenue), class: "#{LINK} text-sm") do
        t(".revenue_registered", year: t("common.year", year: revenue.date.year))
      end
    elsif @document.revenue_registrable?
      button_to t(".register_revenue"), register_revenue_document_path(@document), class: Button.classes(variant: :secondary),
        data: { turbo_confirm: t(".register_revenue_confirm", year: t("common.year", year: @document.issued_on.year), amount: yen(@totals.total)) }
    end
  end

  def status_note
    if @document.draft?
      t(".status_note.draft")
    elsif @document.void?
      t(".status_note.void")
    elsif @document.revenue
      t(".status_note.registered")
    elsif @document.invoice?
      t(".status_note.issued_invoice", total: yen(@totals.total))
    else
      t(".status_note.issued")
    end
  end

  def details
    dl(class: "grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2") do
      detail t("common.client"), [ "#{@recipient.name} #{@recipient.honorific}", @recipient.postal_code.presence && "〒#{@recipient.postal_code}", @recipient.address ].compact_blank.join(" ")
      detail t(".subject"), @document.subject
      detail t(".issued_on"), @document.issued_on.to_s
      detail t(".transacted_on"), @document.transaction_date.to_s
      detail t(".due_on"), @document.due_on.to_s if @document.invoice?
      detail term(:proviso), @document.proviso if @document.receipt?
      detail t(".issuer_address"), [ @issuer.postal_code.presence && "〒#{@issuer.postal_code}", @issuer.address ].compact_blank.join(" ")
      detail t(".bank_account"), [ @issuer.bank&.summary, @issuer.bank&.holder ].compact_blank.join(" / ") if @document.invoice?
      detail t(".notes"), @document.notes
    end
  end

  def detail(label, value)
    div do
      dt(class: "text-xs text-muted") { label }
      dd(class: "whitespace-pre-line text-ink") { value.presence || "—" }
    end
  end

  def lines
    div(class: "overflow-x-auto") do
      table(class: "min-w-full divide-y divide-line") do
        thead do
          tr do
            th(class: TH) { t(".item") }
            th(class: "#{TH} text-right") { t(".quantity") }
            th(class: "#{TH} text-right") { @document.tax_inclusive ? t(".unit_price_inclusive") : t(".unit_price_exclusive") }
            th(class: "#{TH} text-right") { t(".tax_rate") }
            th(class: "#{TH} text-right") { t("common.amount") }
          end
        end
        tbody(class: "divide-y divide-line") do
          @document.lines.each do |line|
            tr do
              td(class: TD) { line.description }
              td(class: "#{TD} text-right") { [ ActiveSupport::NumberHelper.number_to_rounded(line.quantity, precision: 2, strip_insignificant_zeros: true), line.unit ].compact.join(" ") }
              td(class: "#{TD} text-right") { yen(line.unit_price) }
              td(class: "#{TD} text-right") { line.tax_rate_label }
              td(class: "#{TD} text-right") { yen(line.amount) }
            end
          end
        end
      end
    end

    dl(id: "document-totals", class: "ml-auto mt-4 max-w-xs space-y-1 text-sm tabular-nums") do
      @totals.groups.each do |group|
        total_row group.percent ? t(".taxable_at", percent: group.percent) : DocumentLine.enum_label(:tax_rate, :exempt), group.net
        total_row t(".tax_at", percent: group.percent), group.tax if group.percent
      end
      total_row t(".total"), @totals.total
      total_row term(:withholding_tax), -@totals.withholding_tax if @totals.withholding_tax.positive?
      div(class: "flex justify-between border-t border-line pt-2 text-base font-semibold text-ink") do
        dt { t(".amount_due.#{@document.kind}") }
        dd { yen(@totals.amount_due) }
      end
    end
  end

  def total_row(label, amount)
    div(class: "flex justify-between gap-6 text-muted") do
      dt { label }
      dd { yen(amount) }
    end
  end

  def related
    render Card.new(title: t(".related")) do
      ul(class: "space-y-1 text-sm") do
        if (invoice = @document.source_document)
          li { a(href: document_path(invoice), class: LINK) { "#{invoice.kind_label} #{invoice.number}" } }
        end
        @document.receipts.each do |receipt|
          li do
            a(href: document_path(receipt), class: LINK) { "#{receipt.kind_label} #{receipt.number}" }
            span(class: "ml-2 text-muted") { receipt.status_label }
          end
        end
      end
    end
  end
end
