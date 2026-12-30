# frozen_string_literal: true

# 使い方と書類: the four documents, each with a line on what it is.
class Views::Manuals::Index < Views::Base
  def initialize(documents:)
    @documents = documents
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: root_path)

    div(class: "max-w-2xl space-y-4") do
      p(class: "text-sm text-ink") { t(".intro") }
      # The documents are Japanese whatever the interface speaks: say so, and why, in the reader's language.
      p(class: "text-sm text-muted", id: "manual-language") { t(".japanese_only") } unless I18n.locale == :ja

      @documents.each do |document|
        render Card.new do
          div(lang: "ja") do
            a(href: manual_path(document.slug), class: "#{LINK} text-base font-semibold") { document.title }
            p(class: "mt-1 text-sm text-muted") { document.summary }
          end
        end
      end
    end
  end
end
