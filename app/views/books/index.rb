# frozen_string_literal: true

# 帳簿: the user's books, with the one being viewed marked.
class Views::Books::Index < Views::Base
  def initialize(books:, current:)
    @books = books
    @current = current
  end

  def view_template
    render PageHeader.new(title: "帳簿 (Books)") do
      render Button.new(href: new_book_path, size: :sm) { "＋ 帳簿を追加" }
    end
    p(class: "mb-6 text-sm text-muted") do
      "帳簿は、一人の納税者の記録一式です（年度、売上・経費、仕訳、勘定科目、取引先、請求書）。ほかの帳簿とは混ざりません。"
    end

    render Card.new do
      ul(class: "divide-y divide-line") { @books.each { |book| book_row(book) } }
    end
  end

  private

  def book_row(book)
    li(class: "flex flex-wrap items-center justify-between gap-3 py-3 first:pt-0 last:pb-0") do
      div do
        p(class: "text-sm font-medium text-ink") { book.name }
        p(class: "text-xs text-muted") { book.entity_type_label }
      end
      div(class: "flex items-center gap-3") do
        if book == @current
          render Badge.new(text: "表示中", color: :green)
        else
          button_to "切り替え", switch_book_path(book), class: Button.classes(variant: :secondary, size: :sm)
        end
        a(href: edit_book_path(book), class: "text-sm #{LINK}") { "名前を変更" }
      end
    end
  end
end
