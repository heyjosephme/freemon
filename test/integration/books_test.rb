# frozen_string_literal: true

require "test_helper"

# One person with two books: adding, renaming and switching, and each book
# showing only what is in it.
class BooksTest < ActionDispatch::IntegrationTest
  setup do
    @session = sign_in
    @personal = book
    @personal.fiscal_years.create!(year: 2099).expenses.create!(description: "個人の文房具", amount: 1_000, date: Date.new(2099, 1, 10))
    @personal.clients.create!(name: "個人の取引先")
  end

  teardown do
    Rails.configuration.x.demo = false
    Rails.configuration.x.personal = false
  end

  test "with one book there is no switcher, only the 帳簿 page" do
    get fiscal_years_url

    assert_select "#book-switcher", count: 0
    assert_select "nav a[href='#{books_path}']", text: "帳簿"

    get books_url
    assert_select "li", count: 1 do
      assert_select "p", text: "テスト帳簿"
      assert_select "p", text: "個人事業主"
      assert_select "span", text: "表示中"
    end
  end

  test "adding a book makes a sole proprietor's with its own accounts, and moves to it" do
    get new_book_url
    assert_response :success
    assert_select "select", count: 0 # 個人事業主 is the only kind; there is nothing to choose
    assert_no_match(/法人/, response.body)

    assert_difference -> { user.books.count }, 1 do
      post books_url, params: { book: { name: "合同会社ヤマダ", entity_type: "corporation", user_id: create_user.id } }
    end
    company = user.books.order(:id).last

    assert_equal [ "合同会社ヤマダ", "sole_proprietor", user ], [ company.name, company.entity_type, company.user ]
    assert_equal ChartOfAccounts::DEFAULTS.size, company.accounts.count
    assert_equal company, @session.reload.book
    assert_redirected_to root_url
    follow_redirect!
    assert_redirected_to new_fiscal_year_url # an empty book starts with its first year
  end

  test "a book needs a name" do
    assert_no_difference -> { Book.count } do
      post books_url, params: { book: { name: " " } }
    end
    assert_response :unprocessable_entity
    assert_select "p", text: "帳簿の名前を入力してください"
  end

  test "renaming a book" do
    get edit_book_url(@personal)
    assert_select "input[name='book[name]'][value='テスト帳簿']"

    patch book_url(@personal), params: { book: { name: "山田デザイン事務所" } }
    assert_redirected_to books_url
    assert_equal "山田デザイン事務所", @personal.reload.name

    patch book_url(@personal), params: { book: { name: "" } }
    assert_response :unprocessable_entity
    assert_equal "山田デザイン事務所", @personal.reload.name
  end

  test "there is no way to delete a book" do
    assert_raises(ActionController::RoutingError) { Rails.application.routes.recognize_path(book_path(@personal), method: :delete) }
  end

  test "switching shows only the other book's records, and switching back the first's" do
    company = create_book(user: user, name: "合同会社ヤマダ")
    company_year = company.fiscal_years.create!(year: 2099) # the same year in both
    company_year.expenses.create!(description: "会社のサーバー代", amount: 5_000, date: Date.new(2099, 1, 20))
    company.clients.create!(name: "会社の取引先")
    personal_year = @personal.fiscal_years.sole

    # The first book to begin with, with the switcher now that there are two.
    get fiscal_year_expenses_url(personal_year)
    assert_select "td", text: /個人の文房具/
    assert_select "#book-switcher summary", text: /テスト帳簿/
    assert_select "#book-switcher form[action='#{switch_book_path(company)}']"

    post switch_book_url(company)
    assert_redirected_to root_url
    follow_redirect!
    assert_redirected_to fiscal_year_url(company_year)

    get fiscal_year_expenses_url(company_year)
    assert_select "td", text: /会社のサーバー代/
    assert_no_match(/個人の文房具/, response.body) # 「個人のお金・カード」 is one of the list's 支払元 filters
    get clients_url
    assert_select "td", text: /会社の取引先/
    assert_no_match(/個人の取引先/, response.body)
    get fiscal_years_url
    assert_select "#book-switcher summary", text: /合同会社ヤマダ/

    # The first book's pages aren't this book's.
    get fiscal_year_expenses_url(personal_year)
    assert_response :not_found

    post switch_book_url(@personal)
    get fiscal_year_expenses_url(personal_year)
    assert_select "td", text: /個人の文房具/
    assert_no_match(/会社の/, response.body)
  end

  test "each signed-in browser has its own current book" do
    company = create_book(user: user, name: "合同会社ヤマダ")
    post switch_book_url(company)

    other_browser = user.sessions.create!
    assert_equal company, @session.reload.book
    assert_nil other_browser.book # which means the first book
  end

  test "a form sent from a tab left on another book is not acted on" do
    company = create_book(user: user, name: "合同会社ヤマダ")
    post switch_book_url(company) # in another tab

    # The first tab still shows the personal book's 取引先 form, and sends it.
    assert_no_difference -> { Client.count } do
      post clients_url, params: { client: { name: "行き先を間違えた取引先" }, _book: @personal.id }
    end
    assert_redirected_to root_url
    follow_redirect! && follow_redirect!
    assert_select "p", text: /別のタブで帳簿を切り替えたため、この操作は行いませんでした。いま表示しているのは「合同会社ヤマダ」です。/

    # From a page of the current book it goes through, and so does a form without the field.
    assert_difference -> { company.clients.count }, 2 do
      post clients_url, params: { client: { name: "会社の取引先" }, _book: company.id }
      post clients_url, params: { client: { name: "JavaScriptなしの取引先" } }
    end

    # Switching itself is how a stale tab catches up.
    post switch_book_url(@personal), params: { _book: @personal.id }
    assert_equal @personal, @session.reload.book
  end

  test "every page says which book it shows, for the forms on it" do
    get fiscal_years_url
    assert_select "body[data-book='#{@personal.id}']"
  end

  test "the demo has its one book and no way to add, rename or switch" do
    Rails.configuration.x.demo = true

    get fiscal_years_url
    assert_select "nav a[href='#{books_path}']", count: 0
    assert_select "#book-switcher", count: 0

    get books_url
    assert_response :not_found
    assert_no_difference -> { Book.count } do
      post books_url, params: { book: { name: "訪問者の帳簿" } }
    end
    assert_response :not_found
    patch book_url(@personal), params: { book: { name: "書き換え" } }
    assert_response :not_found
    assert_equal "テスト帳簿", @personal.reload.name
  end

  test "the personal instance's owner can keep a second book too" do
    Rails.configuration.x.personal = true
    sign_out

    assert_difference -> { user.books.count }, 1 do
      post books_url, params: { book: { name: "合同会社ヤマダ" } }
    end
    assert_equal "合同会社ヤマダ", Session.order(:id).last.book.name
  end
end
