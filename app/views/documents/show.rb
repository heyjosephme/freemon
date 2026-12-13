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
  end

  def view_template
    render PageHeader.new(title: "#{@document.kind_label} #{@document.number}", back_path: documents_path) do
      render DocumentStatus.new(document: @document)
    end

    div(class: "max-w-4xl space-y-6") do
      actions
      render(Card.new { details })
      render(Card.new(title: "明細 (Line items)") { lines })
      related if @document.source_document || @document.receipts.any?
    end
  end

  private

  def actions
    div(id: "document-actions", class: "flex flex-wrap items-center gap-3") do
      if @document.draft?
        render Button.new(href: edit_document_path(@document), variant: :secondary) { "編集" }
        a(href: pdf_document_path(@document), target: "_blank", rel: "noopener", class: Button.classes(variant: :secondary)) { "PDFプレビュー" }
        button_to "発行する", issue_document_path(@document), class: Button.classes,
          data: { turbo_confirm: "#{@document.kind_label} #{@document.number} を発行しますか？発行後は内容を変更できません。" }
        copy_button
        button_to "削除", document_path(@document), method: :delete, class: Button.classes(variant: :ghost),
          data: { turbo_confirm: "下書き #{@document.number} を削除しますか？" }
      else
        a(href: pdf_document_path(@document), target: "_blank", rel: "noopener", class: Button.classes) { "PDFを開く" }
        revenue_action if @document.invoice?
        if @document.invoice? && @document.issued?
          render Button.new(href: new_document_path(from_document: @document.id), variant: :secondary) { "領収書を作成" }
        end
        copy_button
        if @document.issued? && @document.revenue.nil?
          button_to "無効にする", void_document_path(@document), class: Button.classes(variant: :ghost),
            data: { turbo_confirm: "#{@document.number} を無効にしますか？元には戻せません。" }
        end
      end
    end
    p(class: "text-sm text-muted") { status_note }
  end

  # 複製: next month's copy as a new draft, whatever this one's status.
  def copy_button
    render Button.new(href: new_document_path(copy_from: @document.id), variant: :secondary, title: "翌月分として複製") { "複製" }
  end

  # 売上として登録 until it's registered, then a link to that Revenue instead.
  def revenue_action
    if (revenue = @document.revenue)
      a(href: edit_fiscal_year_revenue_path(revenue.fiscal_year, revenue), class: "#{LINK} text-sm") do
        "売上として登録済み (#{revenue.date.year}年)"
      end
    elsif @document.revenue_registrable?
      button_to "売上として登録", register_revenue_document_path(@document), class: Button.classes(variant: :secondary),
        data: { turbo_confirm: "#{@document.issued_on.year}年の売上に #{yen(@totals.total)} を登録しますか？" }
    end
  end

  def status_note
    if @document.draft?
      "下書きです。発行するとPDFを保存し、内容を変更できなくなります。帳簿には何も記録しません。"
    elsif @document.void?
      "無効にした書類です。"
    elsif @document.revenue
      "発行済みです。無効にするには、先に登録した売上を削除してください。"
    elsif @document.invoice?
      "発行済みです。売上には「売上として登録」を押したときだけ記録します（税込合計 #{yen(@totals.total)}、発行日付）。"
    else
      "発行済みです。"
    end
  end

  def details
    dl(class: "grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2") do
      detail "取引先 (Client)", [ "#{@recipient.name} #{@recipient.honorific}", @recipient.postal_code.presence && "〒#{@recipient.postal_code}", @recipient.address ].compact_blank.join(" ")
      detail "件名 (Subject)", @document.subject
      detail "発行日 (Issue date)", @document.issued_on.to_s
      detail "取引日 (Transaction date)", @document.transaction_date.to_s
      detail "支払期限 (Payment due)", @document.due_on.to_s if @document.invoice?
      detail "但し書き (Proviso)", @document.proviso if @document.receipt?
      detail "備考 (Notes)", @document.notes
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
            th(class: TH) { "品目" }
            th(class: "#{TH} text-right") { "数量" }
            th(class: "#{TH} text-right") { @document.tax_inclusive ? "単価 (税込)" : "単価 (税抜)" }
            th(class: "#{TH} text-right") { "税率" }
            th(class: "#{TH} text-right") { "金額" }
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
        total_row group.percent ? "#{group.percent}% 対象 (税抜)" : "対象外", group.net
        total_row "消費税 #{group.percent}%", group.tax if group.percent
      end
      total_row "合計 (税込)", @totals.total
      total_row "源泉徴収税額", -@totals.withholding_tax if @totals.withholding_tax.positive?
      div(class: "flex justify-between border-t border-line pt-2 text-base font-semibold text-ink") do
        dt { @document.invoice? ? "請求金額" : "領収金額" }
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
    render Card.new(title: "関連する書類 (Related)") do
      ul(class: "space-y-1 text-sm") do
        if (invoice = @document.source_document)
          li { a(href: document_path(invoice), class: LINK) { "請求書 #{invoice.number}" } }
        end
        @document.receipts.each do |receipt|
          li do
            a(href: document_path(receipt), class: LINK) { "領収書 #{receipt.number}" }
            span(class: "ml-2 text-muted") { receipt.status_label }
          end
        end
      end
    end
  end

  def yen(amount) = "#{"-" if amount.negative?}¥#{ActiveSupport::NumberHelper.number_to_delimited(amount.abs)}"
end
