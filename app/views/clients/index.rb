# frozen_string_literal: true

# 取引先: who 請求書 and 領収書 are addressed to.
class Views::Clients::Index < Views::Base
  TH = "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  TD = "px-4 py-3 text-sm text-ink"

  def initialize(clients:)
    @clients = clients
  end

  def view_template
    render PageHeader.new(title: "取引先 (Clients)", back_path: documents_path) do
      render Button.new(href: new_client_path, size: :sm) { "＋ 取引先を追加" }
    end

    if @clients.empty?
      render EmptyState.new(message: "請求書・領収書の宛先を登録します。", action_text: "取引先を追加", action_path: new_client_path)
      return
    end

    render Card.new do
      div(class: "overflow-x-auto") do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: TH) { "名前" }
              th(class: TH) { "住所" }
              th(class: TH) { "支払条件" }
              th(class: TH) { "メモ" }
              th(class: TH) { "" }
            end
          end
          tbody(class: "divide-y divide-line") { @clients.each { |client| client_row(client) } }
        end
      end
    end
  end

  private

  def client_row(client)
    tr do
      td(class: "#{TD} whitespace-nowrap") { "#{client.name} #{client.printed_honorific}" }
      td(class: "#{TD} text-muted") { [ client.postal_code.presence && "〒#{client.postal_code}", client.address ].compact_blank.join(" ") }
      td(class: "#{TD} whitespace-nowrap text-muted") { client.payment_terms_label }
      td(class: "#{TD} text-muted") { client.notes }
      td(class: "#{TD} text-right") do
        div(class: "flex gap-3 justify-end") do
          a(href: new_document_path(kind: :invoice, client_id: client.id), class: "#{LINK} text-sm whitespace-nowrap") { "請求書を作成" }
          a(href: edit_client_path(client), class: "#{LINK} text-sm whitespace-nowrap") { "編集" }
          button_to "削除", client_path(client), method: :delete,
            class: "text-negative hover:underline underline-offset-4 text-sm whitespace-nowrap cursor-pointer",
            data: { turbo_confirm: "取引先「#{client.name}」を削除しますか？" }
        end
      end
    end
  end
end
