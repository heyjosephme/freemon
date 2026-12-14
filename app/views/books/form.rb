# frozen_string_literal: true

class Views::Books::Form < Views::Base
  def initialize(book:)
    @book = book
  end

  def view_template
    form_with(model: @book, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        div(class: "mb-4") do
          f.label :name, "帳簿の名前 (Name)", class: LABEL
          f.text_field :name, class: "block w-full #{INPUT}", autofocus: true, placeholder: "例: 山田デザイン事務所"
          p(class: "mt-1 text-sm text-muted") { "自分でわかる名前で構いません。書類には印字しません。" }
          @book.errors[:name].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
        end
        unless @book.persisted?
          p(class: "mb-4 text-sm text-muted") { "個人事業主の帳簿として、標準の勘定科目とともに作成します。作成後はこの帳簿に切り替わります。" }
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@book.persisted? ? "更新" : "作成", class: Button.classes)
          a(href: books_path, class: Button.classes(variant: :secondary)) { "キャンセル" }
        end
      end
    end
  end
end
