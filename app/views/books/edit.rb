# frozen_string_literal: true

class Views::Books::Edit < Views::Base
  def initialize(book:)
    @book = book
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: books_path)
    render Views::Books::Form.new(book: @book)
  end
end
