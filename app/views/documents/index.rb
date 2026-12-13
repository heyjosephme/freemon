# frozen_string_literal: true

# Every 請求書 and 領収書, newest first. They span years.
class Views::Documents::Index < Views::Base
  TH = "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  TD = "px-4 py-3 text-sm tabular-nums text-ink whitespace-nowrap"

  def initialize(documents:)
    @documents = documents
  end

  def view_template
    render PageHeader.new(title: "請求書・領収書 (Invoices & Receipts)", back_path: root_path) do
      render Button.new(href: new_document_path(kind: :invoice), size: :sm) { "＋ 請求書を作成" }
      render Button.new(href: new_document_path(kind: :receipt), size: :sm, variant: :secondary) { "＋ 領収書を作成" }
    end

    if @documents.empty?
      render EmptyState.new(
        message: "請求書や領収書を作成するとPDFになり、発行した請求書はワンクリックで売上に登録できます。先に事業者情報と取引先を登録してください。",
        action_text: "事業者情報を登録", action_path: edit_business_profile_path
      )
      return
    end

    render Card.new do
      div(class: "overflow-x-auto") do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: TH) { "番号" }
              th(class: TH) { "種類" }
              th(class: TH) { "発行日" }
              th(class: TH) { "取引先" }
              th(class: TH) { "件名" }
              th(class: "#{TH} text-right") { "合計 (税込)" }
              th(class: TH) { "状態" }
              th(class: TH) { "" }
            end
          end
          tbody(class: "divide-y divide-line") { @documents.each { |document| document_row(document) } }
        end
      end
    end
  end

  private

  def document_row(document)
    tr do
      td(class: TD) { a(href: document_path(document), class: LINK) { document.number } }
      td(class: TD) { render Badge.new(text: document.kind_label, color: document.invoice? ? :indigo : :blue) }
      td(class: TD) { document.issued_on.to_s }
      td(class: TD) { document.recipient.name }
      td(class: "#{TD} text-muted") { document.subject }
      td(class: "#{TD} text-right") { "¥#{ActiveSupport::NumberHelper.number_to_delimited(document.totals.total)}" }
      td(class: TD) do
        render DocumentStatus.new(document: document)
        span(class: "ml-2") { render Badge.new(text: "売上登録済み", color: :gray) } if document.revenue
      end
      td(class: "#{TD} text-right") do
        a(href: new_document_path(copy_from: document.id), title: "翌月分として複製", class: "#{LINK} text-sm") { "複製" }
      end
    end
  end
end
