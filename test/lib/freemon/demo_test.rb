# frozen_string_literal: true

require "test_helper"

class Freemon::DemoTest < ActiveSupport::TestCase
  teardown do
    Rails.configuration.x.demo = false
  end

  test "the sample data covers last year in full and this year up to last month" do
    travel_to Time.zone.local(2098, 6, 10) do
      Freemon::Demo.seed_sample_data(book)

      assert_equal [ 2097, 2098 ], book.fiscal_years.order(:year).pluck(:year)
      last_year, this_year = book.fiscal_years.order(:year).to_a
      assert_equal 12, last_year.revenues.where(client_name: "株式会社テックコープ").count
      assert_equal Date.new(2098, 5, 31), this_year.revenues.maximum(:date)
      assert_equal 3, last_year.expenses.asset.count
      # June's two bills wait on the dashboard; every earlier month is recorded.
      assert_equal [ Date.new(2098, 6, 26), Date.new(2098, 6, 27) ], book.recurring_expenses.pending_in(2098).map(&:date)
      assert_empty book.recurring_expenses.pending_in(2097)
      assert book.journal_entries.exists?

      # May's 請求書 is issued and linked to May's sale; June's is a draft.
      invoice = book.documents.issued.sole
      assert_equal [ "INV-2098-001", Date.new(2098, 5, 31), 550_000 ], [ invoice.number, invoice.issued_on, invoice.totals.total ]
      assert_equal this_year.revenues.find_by(client_name: "株式会社テックコープ", date: Date.new(2098, 5, 31)), invoice.revenue
      assert_equal "INV-2098-002", book.documents.draft.sole.number
      assert book.business_profile
      assert_equal [ "東京都渋谷区神宮前1-2-3" ], book.business_addresses.map(&:address)
      assert_equal [ [ "事業用", true ], [ "ネット銀行", false ] ], book.bank_accounts.order(:id).pluck(:label, :is_default)
      assert_equal [ "東京都渋谷区神宮前1-2-3", "サンプル銀行" ], [ invoice.issuer.address, invoice.issuer.bank.bank_name ]
    end
  end

  test "the sample books make a 貸借対照表 that looks real: opening balances, two bank accounts, a mix of 支払元, a sale not paid yet" do
    travel_to Date.new(2031, 7, 15) do
      Freemon::Demo.seed_sample_data(book)
    end
    last_year, this_year = book.fiscal_years.order(:year)
    bank, net = book.bank_journal_accounts

    # 期首残高, on the first year's January 1st: 1,200,000 + 330,000 + 550,000.
    opening = book.opening_entry
    assert_equal [ last_year, Date.new(2030, 1, 1) ], [ opening.fiscal_year, opening.date ]
    assert_equal 2_080_000, OpeningBalances.new(book).capital

    # 支払元: both bank accounts and 事業主借 are used. The book doesn't manage cash, and nothing in it is 現金.
    assert_not book.cash_managed?
    assert_equal 0, JournalEntryLine.where(account: book.cash_account).count
    assert_equal [ "事業主借", "普通預金（ネット銀行）", "普通預金（事業用）" ], book.expenses.includes(:payment_account).map { |expense| expense.payment_account.name }.uniq.sort
    # 入金: June's two invoices aren't due until the end of July, so they are the ones still unpaid; May's came in on June 30th.
    assert_equal [ Date.new(2031, 6, 15), Date.new(2031, 6, 30) ], book.revenues.unreceived.map(&:date)
    assert_equal Date.new(2031, 6, 30), this_year.revenues.find_by!(date: Date.new(2031, 5, 31)).received_on
    # December's was paid in January, so it is this year's cash and last year's 売掛金.
    december = last_year.revenues.find_by!(date: Date.new(2030, 12, 31))
    assert_equal [ Date.new(2031, 1, 31), this_year ], [ december.received_on, december.journal_entries.max_by(&:id).fiscal_year ]

    [ last_year, this_year ].each do |fiscal_year|
      sheet = Nokogiri::HTML5.fragment(ApplicationController.render(Views::FiscalYears::BalanceSheet.new(fiscal_year: fiscal_year), layout: false)).text
      assert_includes sheet, "資産 = 負債 + 資本 ✓"
      assert_no_match(/-¥/, sheet, "no account of #{fiscal_year.year} is below zero")
      [ bank, net ].each { |account| assert_includes sheet, account.display_name }
    end
  end

  test "reset refuses to run outside demo mode and leaves the data alone" do
    fiscal_year = book.fiscal_years.create!(year: 2099)
    fiscal_year.revenues.create!(client_name: "実在の取引先", amount: 100_000, date: Date.new(2099, 1, 31))

    assert_raises(Freemon::Demo::NotDemoError) { Freemon::Demo.reset! }
    assert_raises(Freemon::Demo::NotDemoError) { DemoResetJob.perform_now }
    assert Revenue.exists?(client_name: "実在の取引先")
  end

  test "reset in demo mode replaces what visitors entered with the sample data" do
    Rails.configuration.x.demo = true
    fiscal_year = book.fiscal_years.create!(year: 2099)
    fiscal_year.revenues.create!(client_name: "訪問者の入力", amount: 100_000, date: Date.new(2099, 1, 31))
    book.accounts.create!(code: "999", name: "訪問者の科目", account_type: :expense)
    book.create_business_profile!(name: "訪問者")
    book.business_addresses.create!(address: "訪問者の住所")
    book.bank_accounts.create!(bank_name: "訪問者銀行", number: "0000000")
    visitor = book.clients.create!(name: "訪問者の取引先")
    book.documents.new(client: visitor, issued_on: Date.new(2099, 1, 31)).tap { |d| d.lines.build(description: "訪問者の明細", unit_price: 1_000) }.save!

    user.sessions.create!
    scan = book.receipt_scans.create!(original_filename: "r.jpg", byte_size: 1, sha256: "0" * 64, status: :rejected)
    scan.items.create!(position: 0, extracted: {}, checks: {})

    Freemon::Demo.reset!

    # One user, who nobody signs in as, with the one book every visitor shares.
    assert_equal Freemon::Demo::USER_EMAIL, User.sole.email_address
    assert_equal [ Book.sole, User.sole ], [ Freemon::Demo.book, Freemon::Demo.book.user ]
    assert_equal [ 0, 0, 0 ], [ Session.count, ReceiptScan.count, ReceiptScanItem.count ]
    assert_not Revenue.exists?(client_name: "訪問者の入力")
    assert_not Account.exists?(code: "999")
    assert_not Client.exists?(name: "訪問者の取引先")
    assert_not DocumentLine.exists?(description: "訪問者の明細")
    assert_equal "フリーモン制作室", BusinessProfile.sole.trade_name
    assert_equal [ 1, 2 ], [ BusinessAddress.count, BankAccount.count ]
    assert_not BankAccount.exists?(bank_name: "訪問者銀行")
    assert_equal 0, ActiveStorage::Blob.count # the demo's issued 請求書 stores no PDF
    assert_equal [ Date.current.year - 1, Date.current.year ], FiscalYear.order(:year).pluck(:year)
    assert_equal ChartOfAccounts::DEFAULTS.size + 2, Account.count # and each bank account's own
    assert Freemon::Demo.book.accounts.exists?(code: "401")
  end

  test "seeding the demo makes its user and its book of sample data" do
    Rails.configuration.x.demo = true

    assert_difference -> { User.count } => 1, -> { Book.count } => 1 do
      load Rails.root.join("db/seeds.rb")
    end
    assert_equal 2, Freemon::Demo.book.fiscal_years.count

    assert_no_difference -> { User.count } do
      load Rails.root.join("db/seeds.rb") # a restart doesn't seed twice
    end
  end

  test "the seeds leave a hosted or personal instance empty" do
    assert_no_changes -> { [ User.count, Book.count, Account.count ] } do
      load Rails.root.join("db/seeds.rb")
    end
  end
end
