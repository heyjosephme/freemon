# frozen_string_literal: true

# Every 請求書 and 領収書, newest first. They span years.
class Views::Documents::Index < Views::Base
  TH = "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  TD = "px-4 py-3 text-sm tabular-nums text-ink whitespace-nowrap"

  def initialize(documents:, profile_saved: true, any_clients: true)
    @documents = documents
    @profile_saved = profile_saved
    @any_clients = any_clients
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: root_path) do
      render Button.new(href: new_document_path(kind: :invoice), size: :sm) { t(".new_invoice") }
      render Button.new(href: new_document_path(kind: :receipt), size: :sm, variant: :secondary) { t(".new_receipt") }
    end

    if @documents.empty?
      empty_state
      return
    end

    render Card.new do
      div(class: "overflow-x-auto") do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: TH) { t(".number") }
              th(class: TH) { t(".kind") }
              th(class: TH) { t(".issued_on") }
              th(class: TH) { t("common.client") }
              th(class: TH) { t(".subject") }
              th(class: "#{TH} text-right") { t(".total") }
              th(class: TH) { t(".status") }
              th(class: TH) { "" }
            end
          end
          tbody(class: "divide-y divide-line") { @documents.each { |document| document_row(document) } }
        end
      end
    end
  end

  private

  # Points at the next thing to set up, and stops asking once it's done.
  def empty_state
    if !@profile_saved
      render EmptyState.new(message: t(".needs_profile", intro: t(".intro")), action_text: t(".add_profile"), action_path: business_profile_path)
    elsif !@any_clients
      render EmptyState.new(message: t(".needs_client", intro: t(".intro")), action_text: t(".add_client"), action_path: new_client_path)
    else
      render EmptyState.new(message: t(".intro"), action_text: t(".create_invoice"), action_path: new_document_path(kind: :invoice))
    end
  end

  def document_row(document)
    tr do
      td(class: TD) { a(href: document_path(document), class: LINK) { document.number } }
      td(class: TD) { render Badge.new(text: document.kind_label, color: document.invoice? ? :indigo : :blue) }
      td(class: TD) { document.issued_on.to_s }
      td(class: TD) { document.recipient.name }
      td(class: "#{TD} text-muted") { document.subject }
      td(class: "#{TD} text-right") { "#{yen(document.totals.total)}" }
      td(class: TD) do
        render DocumentStatus.new(document: document)
        span(class: "ml-2") { render Badge.new(text: t(".revenue_registered"), color: :gray) } if document.revenue
      end
      td(class: "#{TD} text-right") do
        a(href: new_document_path(copy_from: document.id), title: t(".copy_title"), class: "#{LINK} text-sm") { t(".copy") }
      end
    end
  end
end
