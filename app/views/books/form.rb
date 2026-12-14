# frozen_string_literal: true

class Views::Books::Form < Views::Base
  def initialize(book:)
    @book = book
  end

  def view_template
    form_with(model: @book, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        div(class: "mb-4") do
          f.label :name, t(".name"), class: LABEL
          f.text_field :name, class: "block w-full #{INPUT}", autofocus: true, placeholder: t(".name_example")
          p(class: "mt-1 text-sm text-muted") { t(".name_hint") }
          @book.errors[:name].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
        end
        unless @book.persisted?
          p(class: "mb-4 text-sm text-muted") { t(".new_book_note") }
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@book.persisted? ? t("common.update") : t("common.create"), class: Button.classes)
          a(href: books_path, class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end
end
