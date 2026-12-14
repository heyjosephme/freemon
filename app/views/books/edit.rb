# frozen_string_literal: true

class Views::Books::Edit < Views::Base
  def initialize(book:)
    @book = book
  end

  def view_template
    render PageHeader.new(title: "帳簿の名前を変更", back_path: books_path)
    render Views::Books::Form.new(book: @book)
  end
end
