# frozen_string_literal: true

# 取引先: who 請求書 and 領収書 are addressed to.
class Views::Clients::Index < Views::Base
  TH = "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  TD = "px-4 py-3 text-sm text-ink"

  def initialize(clients:)
    @clients = clients
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: documents_path) do
      render Button.new(href: new_client_path, size: :sm) { t(".add") }
    end

    if @clients.empty?
      render EmptyState.new(message: t(".empty"), action_text: t(".empty_action"), action_path: new_client_path)
      return
    end

    render Card.new do
      div(class: "overflow-x-auto") do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: TH) { t(".name") }
              th(class: TH) { t(".address") }
              th(class: TH) { t(".payment_terms") }
              th(class: TH) { t("common.notes") }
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
          a(href: new_document_path(kind: :invoice, client_id: client.id), class: "#{LINK} text-sm whitespace-nowrap") { t(".new_invoice") }
          a(href: edit_client_path(client), class: "#{LINK} text-sm whitespace-nowrap") { t("common.edit") }
          button_to t("common.delete"), client_path(client), method: :delete,
            class: "text-negative hover:underline underline-offset-4 text-sm whitespace-nowrap cursor-pointer",
            data: { turbo_confirm: t(".delete_confirm", name: client.name) }
        end
      end
    end
  end
end
