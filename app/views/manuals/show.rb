# frozen_string_literal: true

# One document, as it is printed. Its text is Freemon::Manual's (Markdown in
# docs/manual, Japanese in every language); this page adds the way back and
# 印刷. A form (the 事務手続の規程) prints as the form alone: how to use it and
# what it is are for the screen.
class Views::Manuals::Show < Views::Base
  def initialize(document:, mode:)
    @document = document
    @mode = mode # whose instance this is: "personal" or "hosted"
  end

  def view_template
    div(class: "print:hidden") do
      render PageHeader.new(title: t(".title"), back_path: manuals_path) do
        render PrintButton.new
      end
      p(class: "mb-4 text-sm text-muted", id: "manual-language") { t("views.manuals.index.japanese_only") } unless I18n.locale == :ja
    end

    article(class: "manual max-w-3xl", lang: "ja", id: "manual") do
      unless @document.form?
        h1 { @document.title }
        div(class: "manual-header") { raw safe(@document.header(mode: @mode)) }
      end
      raw safe(@document.body(mode: @mode))
      div(class: "manual-note #{"print:hidden" if @document.form?}") { raw safe(@document.note(mode: @mode)) }
    end
  end
end
