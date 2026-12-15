# frozen_string_literal: true

# 帳簿: the signed-in user's own books. Most people have one and never come
# here; someone who keeps a second (a company's beside their own) adds it,
# names it and switches between them. There is no deleting a book. The demo
# has one shared book and none of this.
class BooksController < ApplicationController
  before_action :not_in_the_demo
  before_action :set_book, only: [ :edit, :update, :switch, :dismiss_received_notice ]
  # 切り替え is how a tab left on another book catches up, so it is never refused as stale.
  skip_before_action :refuse_form_from_another_book, only: :switch

  def index
    render Views::Books::Index.new(books: books.order(:id), current: Current.book)
  end

  def new
    render Views::Books::New.new(book: books.new)
  end

  # A new book is always a sole proprietor's for now, and comes with its chart
  # of accounts. The session moves to it, to start its first year.
  def create
    @book = books.new(book_params)
    if @book.save
      Current.session.update!(book: @book)
      redirect_to root_path, notice: t("flash.books.created", name: @book.name)
    else
      render Views::Books::New.new(book: @book), status: :unprocessable_entity
    end
  end

  def edit
    render Views::Books::Edit.new(book: @book)
  end

  def update
    if @book.update(book_params)
      redirect_to books_path, notice: t("flash.books.renamed")
    else
      render Views::Books::Edit.new(book: @book), status: :unprocessable_entity
    end
  end

  def switch
    Current.session.update!(book: @book)
    redirect_to root_path, notice: t("flash.books.switched", name: @book.name), status: :see_other
  end

  # The note has been read; it doesn't come back.
  def dismiss_received_notice
    @book.update!(received_notice: false)
    redirect_back_or_to root_path, status: :see_other
  end

  private

  # The user's own books: anyone else's id is a 404.
  def books = Current.user.books

  def set_book
    @book = books.find(params[:id])
  end

  def not_in_the_demo
    head :not_found if Freemon::Mode.demo?
  end

  def book_params
    params.expect(book: [ :name ])
  end
end
