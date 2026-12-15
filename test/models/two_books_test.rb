# frozen_string_literal: true

require "test_helper"

# Two books with the same years, account codes and document numbers, side by
# side. Nothing one of them does reaches the other.
class TwoBooksTest < ActiveSupport::TestCase
  setup do
    @mine = create_book(name: "自分の帳簿")
    @theirs = create_book(name: "他人の帳簿")
  end

  test "both books can have the same year, and each only once" do
    @mine.fiscal_years.create!(year: 2026)
    @theirs.fiscal_years.create!(year: 2026)

    again = @mine.fiscal_years.new(year: 2026)
    assert_not again.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { again.save!(validate: false) }
  end

  test "a year's neighbours are the same book's" do
    mine = [ 2024, 2025, 2026 ].map { |year| @mine.fiscal_years.create!(year: year) }
    theirs = [ 2024, 2026 ].map { |year| @theirs.fiscal_years.create!(year: year) }
    lone = @theirs.fiscal_years.create!(year: 2022)

    assert_equal [ mine.first, mine.last ], [ mine.second.previous_year, mine.second.following_year ]
    assert_equal [ nil, nil ], [ theirs.last.previous_year, theirs.first.following_year ] # mine has 2025; theirs doesn't
    assert_equal [ nil, nil ], [ lone.previous_year, lone.following_year ]
  end

  test "last year's 消費税 is carried in from the same book only" do
    # Theirs pays ¥200,000 on 2025's sales in 2026; mine had no 2025 sales at all.
    @theirs.fiscal_years.create!(year: 2025, consumption_tax_timing: :when_paid)
           .revenues.create!(client_name: "他人商事", amount: 11_000_000, date: Date.new(2025, 6, 30))
    @mine.fiscal_years.create!(year: 2025, consumption_tax_timing: :when_paid)
    mine = @mine.fiscal_years.create!(year: 2026)
    theirs = @theirs.fiscal_years.create!(year: 2026)

    assert_equal 200_000, theirs.consumption_tax_carried_in # 11,000,000 × 10/110 × 20% (2割特例)
    assert_equal 0, mine.consumption_tax_carried_in
    assert_equal 0, IncomeTaxCalculator.new(mine).calculate[:consumption_tax_expense]
  end

  test "home, the latest year and the year to start next are each book's own" do
    travel_to Time.zone.local(2025, 6, 10) do
      @mine.fiscal_years.create!(year: 2023)
      this_year = @theirs.fiscal_years.create!(year: 2025)
      @theirs.fiscal_years.create!(year: 2024)

      assert_equal 2023, @mine.fiscal_years.home.year
      assert_equal this_year, @theirs.fiscal_years.home
      assert_equal [ 2023, 2025 ], [ @mine.fiscal_years.latest.year, @theirs.fiscal_years.latest.year ]
      assert_equal [ 2025, 2023 ], [ @mine.fiscal_years.suggested_new_year, @theirs.fiscal_years.suggested_new_year ]
      assert_nil create_book.fiscal_years.home
    end
  end

  test "a year counts the depreciation of its own book's assets only" do
    asset = { description: "カメラ", amount: 480_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 5,
              category: :equipment, date: Date.new(2025, 6, 10) }
    @theirs.fiscal_years.create!(year: 2025).expenses.create!(asset)
    @mine.fiscal_years.create!(year: 2025)
    mine = @mine.fiscal_years.create!(year: 2026)
    theirs = @theirs.fiscal_years.create!(year: 2026)

    assert_equal 96_000, theirs.total_expenses # 480,000 × 0.200
    assert_equal 0, mine.total_expenses
    assert_empty mine.depreciable_assets
    assert_empty mine.depreciation_table_assets
  end

  test "償却資産税 values the book's own assets only" do
    theirs = @theirs.fiscal_years.create!(year: 2026)
    theirs.expenses.create!(description: "他人の機械", amount: 2_400_000, kind: :asset, accounting_method: :normal_depreciation,
                            useful_life: 10, category: :equipment, date: Date.new(2026, 2, 1))
    mine = @mine.fiscal_years.create!(year: 2026)

    assert_equal 1, FixedAssetTaxEstimator.new(theirs).calculate[:rows].size
    assert_empty FixedAssetTaxEstimator.new(mine).calculate[:rows]
  end

  test "複製 into next January needs the next year in the same book" do
    december = @mine.fiscal_years.create!(year: 2025).revenues.create!(client_name: "テスト社", amount: 100_000, date: Date.new(2025, 12, 25))
    @theirs.fiscal_years.create!(year: 2026)

    assert_nil december.next_month_fiscal_year # theirs has 2026; mine doesn't yet

    next_year = @mine.fiscal_years.create!(year: 2026)
    assert_equal next_year, december.next_month_fiscal_year
  end

  # --- the journal

  test "both books have the same account codes, and each code once per book" do
    assert_equal @mine.accounts.ordered.pluck(:code), @theirs.accounts.ordered.pluck(:code)

    again = @mine.accounts.new(code: "401", name: "売上高その2", account_type: :revenue)
    assert_not again.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { again.save!(validate: false) }
    assert @mine.accounts.create(code: "599", name: "研究費", account_type: :expense).persisted?
    assert @theirs.accounts.create(code: "599", name: "研究費", account_type: :expense).persisted?
  end

  test "sales and expenses post to their own book's accounts and years" do
    [ @mine, @theirs ].each do |book|
      fiscal_year = book.fiscal_years.create!(year: 2026)
      fiscal_year.revenues.create!(client_name: "テスト社", amount: 550_000, withholding_tax: 51_050, date: Date.new(2026, 3, 31))
      fiscal_year.expenses.create!(description: "家賃", amount: 100_000, category: :office, business_ratio: 40, date: Date.new(2026, 4, 27))
    end

    [ @mine, @theirs ].each do |book|
      lines = JournalEntryLine.where(journal_entry: book.journal_entries)

      assert_equal [ book.id ], lines.joins(:account).distinct.pluck("accounts.book_id")
      assert_equal [ book.id ], book.journal_entries.joins(:fiscal_year).distinct.pluck("fiscal_years.book_id")
      # 売上 550,000 = 売掛金 498,950 + 事業主貸 51,050; 家賃 100,000 = 地代家賃 40,000 + 事業主貸 60,000;
      # 消費税 (2割特例) 550,000 × 10/110 × 20% = 10,000 as 租税公課 / 未払金.
      assert_equal({ "102" => 100_000, "103" => 498_950, "190" => 111_050, "202" => 10_000, "401" => 550_000, "501" => 10_000, "505" => 40_000 },
                   lines.joins(:account).group("accounts.code").sum(:amount))
    end
  end

  test "an asset's depreciation posts to the years of its own book only" do
    mine = [ 2023, 2024 ].map { |year| @mine.fiscal_years.create!(year: year) }
    theirs = [ 2023, 2024, 2025 ].map { |year| @theirs.fiscal_years.create!(year: year) }

    mine.first.expenses.create!(description: "自分のカメラ", amount: 480_000, kind: :asset, accounting_method: :normal_depreciation,
                                useful_life: 5, category: :equipment, date: Date.new(2023, 6, 10))

    assert_equal [ "減価償却: 自分のカメラ" ], mine.second.journal_entries.pluck(:description)
    assert_empty JournalEntry.where(fiscal_year: theirs) # their 2024 and 2025 get nothing

    # A year started later picks up its share, in the right book.
    later = @mine.fiscal_years.create!(year: 2025)
    @theirs.fiscal_years.create!(year: 2026)
    assert_equal [ "減価償却: 自分のカメラ" ], later.journal_entries.pluck(:description)
    assert_empty JournalEntry.where(fiscal_year: @theirs.fiscal_years)
  end

  test "消費税's payment lands in the next year of the same book" do
    @theirs.fiscal_years.create!(year: 2026)
    mine = @mine.fiscal_years.create!(year: 2025)
    mine.revenues.create!(client_name: "テスト社", amount: 1_100_000, date: Date.new(2025, 3, 31))

    assert_equal [ "2025年分 消費税（未払計上）" ], JournalEntry.where(source: mine).pluck(:description) # no 2026 of mine to pay it in
    assert_empty JournalEntry.where(fiscal_year: @theirs.fiscal_years)

    next_year = @mine.fiscal_years.create!(year: 2026)
    assert_equal [ "2025年分 消費税の納付" ], next_year.journal_entries.pluck(:description)
    assert_empty JournalEntry.where(fiscal_year: @theirs.fiscal_years)
  end

  test "each book's bank accounts get that book's own journal accounts, under the same codes" do
    mine = @mine.bank_accounts.create!(label: "自分の口座", bank_name: "自分銀行", number: "1")
    theirs = @theirs.bank_accounts.create!(label: "他人の口座", bank_name: "他人銀行", number: "2")

    assert_equal [ [ "102-1", @mine ], [ "102-1", @theirs ] ], [ mine, theirs ].map { |bank| [ bank.account.code, bank.account.book ] }
    assert_equal [ "事業用口座（自分の口座）" ], @mine.deposit_choices.map(&:first)
    assert_equal @mine.accounts.where(code: %w[102-1 290]).pluck(:id).sort, @mine.payment_source_choices.map(&:last).sort

    # One book managing cash doesn't offer it in the other.
    @mine.update!(cash_managed: true)
    assert_includes @mine.deposit_choices.map(&:last), @mine.cash_account.id
    assert_equal [ "事業用口座（他人の口座）" ], @theirs.deposit_choices.map(&:first)
  end

  test "sales are collected, cash is counted and 消費税 is paid in each book's own accounts and years" do
    [ @mine, @theirs ].each { |book| book.bank_accounts.create!(bank_name: "#{book.name}の銀行", number: "1") }
    mine = @mine.fiscal_years.create!(year: 2025)
    theirs = @theirs.fiscal_years.create!(year: 2025)
    # Mine is paid in January 2026, a year only theirs has.
    sale = mine.revenues.create!(client_name: "自分商事", amount: 550_000, date: Date.new(2025, 12, 31), received_on: Date.new(2026, 1, 31),
                                 deposit_account: @mine.default_deposit_account)
    theirs_2026 = @theirs.fiscal_years.create!(year: 2026)

    assert_equal 1, sale.reload.journal_entries.count, "their 2026 is not a year of my book"
    assert_equal 0, CashflowReport.new(theirs_2026).totals[:revenue]
    assert_equal 0, JournalEntryLine.joins(:journal_entry).where(journal_entries: { fiscal_year_id: [ theirs.id, theirs_2026.id ] }).count
  end

  test "opening balances are each book's own, and follow that book's earliest year only" do
    mine = @mine.fiscal_years.create!(year: 2025)
    @theirs.fiscal_years.create!(year: 2025)
    OpeningBalances.new(@mine).save(@mine.accounts.find_by!(code: "102").id.to_s => "30000")

    assert_not @theirs.fiscal_years.create!(year: 2024).took_opening_balances
    assert_nil @theirs.opening_entry
    assert_equal mine, @mine.reload.opening_entry.fiscal_year
    assert_equal 0, OpeningBalances.new(@theirs).capital
  end

  test "a journal line can't use another book's account" do
    entry = @mine.fiscal_years.create!(year: 2026).journal_entries.build(date: Date.new(2026, 1, 1), description: "よその科目")
    entry.lines.build(account: @theirs.accounts.find_by!(code: "102"), side: :debit, amount: 1_000)
    entry.lines.build(account: @mine.accounts.find_by!(code: "290"), side: :credit, amount: 1_000)

    assert_not entry.save
    assert_equal [ "この帳簿の勘定科目を選んでください" ], entry.lines.first.errors[:account]
  end

  test "a book's 損益計算書 and 貸借対照表 don't change with what another book holds" do
    fill = lambda do |book, sale|
      earlier, year = [ 2025, 2026 ].map { |y| book.fiscal_years.create!(year: y) }
      earlier.revenues.create!(client_name: "テスト社", amount: sale, date: Date.new(2025, 5, 31))
      earlier.expenses.create!(description: "カメラ", amount: 480_000, kind: :asset, accounting_method: :normal_depreciation,
                               useful_life: 5, category: :equipment, date: Date.new(2025, 6, 10))
      year.revenues.create!(client_name: "テスト社", amount: sale, date: Date.new(2026, 5, 31))
      year.expenses.create!(description: "家賃", amount: 100_000, category: :office, business_ratio: 40, date: Date.new(2026, 4, 27))
      year
    end
    reports = lambda do |fiscal_year|
      [ Views::FiscalYears::IncomeStatement, Views::FiscalYears::BalanceSheet ].map do |view|
        Nokogiri::HTML5.fragment(ApplicationController.render(view.new(fiscal_year: fiscal_year), layout: false)).text
      end
    end

    mine = fill.(@mine, 3_300_000)
    alone = reports.(mine)
    assert_includes alone.first, "¥3,300,000"

    theirs = fill.(@theirs, 9_900_000)
    @theirs.fiscal_years.create!(year: 2024).revenues.create!(client_name: "古い売上", amount: 7_700_000, date: Date.new(2024, 5, 31))
    @theirs.accounts.create!(code: "599", name: "他人の科目", account_type: :asset)

    assert_equal alone, reports.(mine.reload)
    assert_includes reports.(theirs).first, "¥9,900,000"
  end

  # --- 定期経費

  test "a 定期経費 is recorded in its own book's year, and waits only on its own book's dashboard" do
    template = @mine.recurring_expenses.create!(description: "家賃", amount: 80_000, starts_on: Date.new(2026, 1, 27))
    @theirs.fiscal_years.create!(year: 2026)

    # Theirs has a 2026, mine doesn't: there is nowhere to record it yet.
    assert_raises(ActiveRecord::RecordNotFound) { template.expense_for(Date.new(2026, 1, 1)) }

    mine = @mine.fiscal_years.create!(year: 2026)
    expense = template.expense_for(Date.new(2026, 1, 1))
    assert_equal mine, expense.fiscal_year
    assert expense.save

    through = { through: Date.new(2026, 2, 28) }
    assert_equal [ Date.new(2026, 2, 27) ], @mine.recurring_expenses.pending_in(2026, **through).map(&:date)
    assert_empty @theirs.recurring_expenses.pending_in(2026, **through)
  end

  test "an expense can't be linked to another book's 定期経費" do
    template = @theirs.recurring_expenses.create!(description: "他人の家賃", amount: 80_000, starts_on: Date.new(2026, 1, 27))
    expense = @mine.fiscal_years.create!(year: 2026).expenses.build(description: "家賃", amount: 80_000, date: Date.new(2026, 1, 27),
                                                                    recurring_expense: template, recurring_month: Date.new(2026, 1, 1))

    assert_not expense.valid?
    assert_equal [ "この帳簿の定期経費ではありません" ], expense.errors[:recurring_expense]
  end

  test "定期経費にする keeps the template in the expense's book" do
    expense = @mine.fiscal_years.create!(year: 2026).expenses.create!(description: "回線", amount: 6_000, date: Date.new(2026, 1, 27))

    assert_equal @mine, RecurringExpense.from_expense(expense, today: Date.new(2026, 2, 1)).book
  end

  # --- 請求書・領収書

  test "document numbers run per book, and the same number can be used in both" do
    documents = [ @mine, @theirs, @mine ].map do |book|
      client = book.clients.first || book.clients.create!(name: "テスト社")
      book.documents.new(client: client, issued_on: Date.new(2026, 6, 30)).tap { |d| d.lines.build(description: "作業", unit_price: 10_000) }.tap(&:save!)
    end

    assert_equal %w[INV-2026-001 INV-2026-001 INV-2026-002], documents.map(&:number)
    assert_equal "INV-2026-002", @theirs.documents.next_number(:invoice, 2026)

    clash = @mine.documents.new(client: @mine.clients.first, issued_on: Date.new(2026, 7, 31), number: "INV-2026-001")
    clash.lines.build(description: "作業", unit_price: 10_000)
    assert_not clash.valid?
    assert_equal [ "すでに使われています" ], clash.errors[:number]
    assert_raises(ActiveRecord::RecordNotUnique) { clash.save!(validate: false) }
  end

  test "a document is issued with its own book's 事業者情報" do
    @theirs.create_business_profile!(trade_name: "他人事務所")
    document = @mine.documents.new(client: @mine.clients.create!(name: "テスト社"), issued_on: Date.new(2026, 6, 30))
    document.lines.build(description: "作業", unit_price: 10_000)
    document.save!

    assert_raises(Document::NotIssuable) { document.issue! } # theirs is saved; mine isn't

    @mine.create_business_profile!(trade_name: "自分事務所")
    document.reload.issue!
    text = PDF::Reader.new(StringIO.new(document.pdf.download)).pages.flat_map { |page| page.runs.map(&:text) }.join(" ")
    assert_includes text, "自分事務所"
    assert_not_includes text, "他人事務所"
  end

  test "売上として登録 goes to the year of the document's own book" do
    @mine.create_business_profile!(trade_name: "自分事務所")
    document = @mine.documents.new(client: @mine.clients.create!(name: "テスト社"), issued_on: Date.new(2026, 6, 30))
    document.lines.build(description: "作業", unit_price: 10_000)
    document.save!
    document.issue!
    theirs = @theirs.fiscal_years.create!(year: 2026)

    error = assert_raises(Document::MissingFiscalYear) { document.register_revenue! } # theirs has 2026; mine doesn't
    assert_equal 2026, error.year
    assert_empty theirs.revenues

    mine = @mine.fiscal_years.create!(year: 2026)
    assert_equal mine, document.register_revenue!.fiscal_year
    assert_empty theirs.revenues.reload
  end

  test "a document can't point at another book's client, 請求書 or sale" do
    client = @theirs.clients.create!(name: "他人の取引先")
    sale = @theirs.fiscal_years.create!(year: 2026).revenues.create!(client_name: "他人の取引先", amount: 11_000, date: Date.new(2026, 6, 30))
    @theirs.create_business_profile!(trade_name: "他人事務所")
    invoice = @theirs.documents.new(client: client, issued_on: Date.new(2026, 6, 30)).tap { |d| d.lines.build(description: "作業", unit_price: 10_000) }
    invoice.save!
    invoice.issue!

    document = @mine.documents.new(client: client, issued_on: Date.new(2026, 6, 30), kind: :receipt, source_document: invoice, revenue: sale)
    document.lines.build(description: "作業", unit_price: 10_000)

    assert_not document.valid?
    assert_equal [ "この帳簿の取引先を選択してください", "この帳簿の請求書ではありません", "この帳簿の売上ではありません" ],
                 document.errors.where(:client).map(&:message) + document.errors[:source_document] + document.errors[:revenue]
  end

  test "複製 and a 領収書 from a 請求書 stay in the source's book" do
    @mine.create_business_profile!(trade_name: "自分事務所")
    invoice = @mine.documents.new(client: @mine.clients.create!(name: "テスト社"), issued_on: Date.new(2026, 6, 30))
    invoice.lines.build(description: "作業", unit_price: 10_000)
    invoice.save!
    invoice.issue!

    assert_equal [ @mine, @mine ], [ Document.copy_of(invoice).book, Document.receipt_from(invoice).book ]
  end
end
