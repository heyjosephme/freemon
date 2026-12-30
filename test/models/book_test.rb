# frozen_string_literal: true

require "test_helper"

class BookTest < ActiveSupport::TestCase
  test "a new book has the whole chart of accounts, as its own copy" do
    first = create_book
    second = create_book

    assert_equal ChartOfAccounts::DEFAULTS.pluck(:code), first.accounts.ordered.pluck(:code)
    assert_equal first.accounts.ordered.pluck(:code, :name, :account_type), second.accounts.ordered.pluck(:code, :name, :account_type)
    assert_empty first.account_ids & second.account_ids
    assert first.accounts.all?(&:system_default)
  end

  test "seeding the chart again adds only what is missing" do
    book.accounts.find_by!(code: "512").destroy!
    book.accounts.find_by!(code: "510").update!(name: "その他の経費")

    assert_difference -> { book.accounts.count }, 1 do
      ChartOfAccounts.seed(book)
    end
    assert_equal "その他の経費", book.accounts.find_by!(code: "510").name
    assert_no_difference -> { Account.count } do
      ChartOfAccounts.seed(book)
    end
  end

  test "a book is a sole proprietor's unless it says otherwise" do
    assert book.sole_proprietor?
    assert_equal({ "sole_proprietor" => 0, "corporation" => 1 }, Book.entity_types)
  end

  test "a book needs a name and an owner" do
    nameless = Book.new(user: user, name: " ")
    assert_not nameless.valid?
    assert_equal [ "帳簿の名前を入力してください" ], nameless.errors[:name]
    assert_not Book.new(name: "帳簿").valid?
  end

  test "one user can keep several books, and each stays with its user" do
    first = book
    second = create_book(user: user, name: "合同会社の帳簿")
    someone_elses = create_book

    assert_equal [ first, second ], user.books.order(:id).to_a
    assert_not_includes user.books, someone_elses
  end

  test "the profile is the saved 事業者情報, or a new one for this book" do
    assert_not book.profile.persisted?
    assert_equal book, book.profile.book

    saved = book.create_business_profile!(name: "山田 太郎")
    assert_equal saved, book.reload.profile
  end

  test "a book has one 事業者情報" do
    book.create_business_profile!(name: "山田 太郎")
    second = BusinessProfile.new(book: book, name: "山田 花子")

    assert_not second.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { second.save!(validate: false) }
  end

  test "records reach their book through the fiscal year" do
    fiscal_year = book.fiscal_years.create!(year: 2099)
    expense = fiscal_year.expenses.create!(description: "文房具", amount: 1_000, date: Date.new(2099, 1, 10))
    revenue = fiscal_year.revenues.create!(client_name: "テスト社", amount: 10_000, date: Date.new(2099, 1, 31))

    assert_equal [ book, book, book ], [ expense.book, revenue.book, revenue.journal_entry.book ]
    assert_equal book, fiscal_year.expenses.build.book # before it is saved, too
    assert_equal [ [ expense ], [ revenue ] ], [ book.expenses.to_a, book.revenues.to_a ]
  end
  test "recent payees are this book's own, the latest used first, each once, up to the limit" do
    mine = create_book
    year = mine.fiscal_years.create!(year: 2099)
    earlier = mine.fiscal_years.create!(year: 2098)
    pay = ->(fiscal_year, payee, date) { fiscal_year.expenses.create!(description: "x", amount: 100, date: date, payee: payee) }
    pay.(year, "ほしぞら書房", Date.new(2099, 1, 5))
    pay.(year, "つばめ光ネット", Date.new(2099, 3, 1))
    pay.(year, "ほしぞら書房", Date.new(2099, 6, 1)) # used again later: once in the list, first
    pay.(earlier, "カメラのひかり堂", Date.new(2098, 12, 1))
    pay.(year, nil, Date.new(2099, 7, 1))
    theirs = create_book
    pay.(theirs.fiscal_years.create!(year: 2099), "よその店", Date.new(2099, 8, 1))

    assert_equal %w[ほしぞら書房 つばめ光ネット カメラのひかり堂], mine.recent_payees
    assert_equal %w[ほしぞら書房 つばめ光ネット], mine.recent_payees(limit: 2)
    assert_equal %w[よその店], theirs.recent_payees
    assert_empty create_book.recent_payees
  end
end
