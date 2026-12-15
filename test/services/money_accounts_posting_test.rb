# frozen_string_literal: true

require "test_helper"

# Where money moves in the journal: an expense's 支払元, a sale's 入金 and its
# 入金先, and the 消費税 payment. A record that names no account posts to the
# plain 普通預金 (102), as everything did before (JournalEntrySyncTest).
class MoneyAccountsPostingTest < ActiveSupport::TestCase
  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2025)
    @bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567")
    @net = book.bank_accounts.create!(bank_name: "ネット銀行", number: "7654321")
  end

  # --- bank accounts are journal accounts

  test "a bank account gets its own asset account under 普通預金, named after it" do
    assert_equal [ [ "102-1", "普通預金（事業用）", "asset" ], [ "102-2", "普通預金（ネット銀行）", "asset" ] ],
                 [ @bank, @net ].map { |bank| bank.account.attributes.values_at("code", "name", "account_type") }
    assert_equal [ book, book ], [ @bank, @net ].map { |bank| bank.account.book }
    assert_equal "102 普通預金", book.accounts.find_by!(code: "102").display_name # the plain one stays
  end

  test "renaming the bank account renames its journal account, and a 当座 account is 当座預金" do
    account = @bank.account

    @bank.update!(label: "メイン")
    assert_equal "普通預金（メイン）", account.reload.name

    @bank.update!(label: nil, account_type: :checking)
    assert_equal "当座預金（サンプル銀行）", account.reload.name
    assert_equal "102-1", account.code
  end

  test "a deleted bank account keeps its journal account and what was posted to it, and is no longer offered" do
    expense = create_expense(amount: 5_000, payment_account: @net.account)
    account = @net.account

    assert_no_difference -> { book.accounts.count } do
      @net.destroy!
    end

    assert_equal [ [ "debit", "雑費", 5_000 ], [ "credit", "普通預金（ネット銀行）", 5_000 ] ], lines(expense.reload.journal_entries.sole)
    assert_equal account, expense.payment_account
    assert_not_includes book.payment_source_choices.map(&:last), account.id
    assert_includes book.payment_source_choices(current: account).map(&:last), account.id # still shown on the expense that has it

    # A new bank account doesn't take the old one's code.
    assert_equal "102-3", book.bank_accounts.create!(bank_name: "別の銀行", number: "1").account.code
  end

  test "a 定期経費 paid from a deleted bank account goes back to the book's default" do
    template = book.recurring_expenses.create!(description: "回線", amount: 6_000, starts_on: Date.new(2025, 1, 27), payment_account: @net.account)

    @net.destroy!

    assert_nil template.reload.payment_account
    assert_equal @bank.account, template.expense_for(Date.new(2025, 1, 1)).payment_account
  end

  # --- 支払元

  test "an expense is credited to the bank account it was paid from, 家事按分 unchanged" do
    expense = create_expense(amount: 10_000, business_ratio: 80, payment_account: @bank.account)

    assert_equal [ [ "debit", "事業主貸", 2_000 ], [ "debit", "雑費", 8_000 ], [ "credit", "普通預金（事業用）", 10_000 ] ],
                 lines(expense.journal_entries.sole)
  end

  test "paid in cash, an expense is credited to 現金; paid by the owner, to 事業主借" do
    cash = create_expense(amount: 2_400, payment_account: book.cash_account)
    own = create_expense(amount: 18_000, category: :entertainment, business_ratio: 50, payment_account: book.owner_account)

    assert_equal [ [ "debit", "雑費", 2_400 ], [ "credit", "現金", 2_400 ] ], lines(cash.journal_entries.sole)
    assert_equal [ [ "debit", "事業主貸", 9_000 ], [ "debit", "接待交際費", 9_000 ], [ "credit", "事業主借", 18_000 ] ], lines(own.journal_entries.sole)
  end

  test "an expense with no 支払元 is credited to the plain 普通預金, as before" do
    expense = create_expense(amount: 10_000)

    assert_nil expense.payment_account
    assert_equal [ [ "debit", "雑費", 10_000 ], [ "credit", "普通預金", 10_000 ] ], lines(expense.journal_entries.sole)
  end

  test "an asset is bought from its 支払元; its depreciation doesn't touch it" do
    camera = create_expense(amount: 480_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 5,
                            category: :equipment, date: Date.new(2025, 7, 1), payment_account: @net.account)

    bought, depreciated = camera.journal_entries.order(:date)
    assert_equal [ [ "debit", "工具器具備品", 480_000 ], [ "credit", "普通預金（ネット銀行）", 480_000 ] ], lines(bought)
    # 480,000 × 0.200 × 6/12 = 48,000
    assert_equal [ [ "debit", "減価償却費", 48_000 ], [ "credit", "工具器具備品", 48_000 ] ], lines(depreciated)
  end

  test "an expense can't be paid from another book's account, or from an account that isn't money" do
    other = create_book.accounts.find_by!(code: "101")

    assert_equal [ "この帳簿の口座を選択してください" ], build_expense(payment_account: other).tap(&:valid?).errors[:payment_account]
    assert_predicate build_expense(payment_account: book.accounts.find_by!(code: "401")), :invalid?
    assert_predicate build_expense(payment_account: book.cash_account), :valid?
  end

  test "a new expense starts on the default bank account; without one, on 現金 only where the book manages cash" do
    assert_equal @bank.account, book.default_payment_account

    @net.make_default!
    assert_equal @net.account, book.default_payment_account

    bare = create_book
    assert_nil bare.default_payment_account # the plain 普通預金
    assert_nil bare.default_deposit_account # a sale comes into the plain 普通預金 too

    bare.update!(cash_managed: true)
    assert_equal "現金", bare.default_payment_account.name
    assert_nil bare.default_deposit_account
  end

  test "a bill recorded from a 定期経費 is paid from the template's 支払元, else the default at that time" do
    fixed = book.recurring_expenses.create!(description: "回線", amount: 6_000, starts_on: Date.new(2025, 1, 27), payment_account: @net.account)
    following = book.recurring_expenses.create!(description: "電気", amount: 9_000, starts_on: Date.new(2025, 1, 26))

    assert_equal @net.account, fixed.expense_for(Date.new(2025, 1, 1)).payment_account
    assert_equal @bank.account, following.expense_for(Date.new(2025, 1, 1)).payment_account

    @net.make_default!
    assert_equal @net.account, following.expense_for(Date.new(2025, 2, 1)).payment_account

    bill = following.expense_for(Date.new(2025, 2, 1)).tap(&:save!)
    assert_equal [ [ "debit", "雑費", 9_000 ], [ "credit", "普通預金（ネット銀行）", 9_000 ] ], lines(bill.journal_entries.sole)
  end

  # --- 入金

  test "a sale that hasn't been received stays in 売掛金" do
    sale = create_revenue(amount: 550_000)

    assert_not sale.received?
    assert_equal [ [ [ "debit", "売掛金", 550_000 ], [ "credit", "売上高", 550_000 ] ] ], sale.journal_entries.map { |entry| lines(entry) }
  end

  test "once received, a second entry on that date moves it from 売掛金 into the bank account" do
    sale = create_revenue(amount: 550_000, date: Date.new(2025, 6, 30), received_on: Date.new(2025, 7, 31), deposit_account: @bank.account)

    sold, collected = sale.journal_entries.order(:date)
    assert_equal [ [ "debit", "売掛金", 550_000 ], [ "credit", "売上高", 550_000 ] ], lines(sold)
    assert_equal [ Date.new(2025, 7, 31), "入金: 取引先" ], [ collected.date, collected.description ]
    assert_equal [ [ "debit", "普通預金（事業用）", 550_000 ], [ "credit", "売掛金", 550_000 ] ], lines(collected)
    assert_equal sold, sale.journal_entry
  end

  test "what is collected is the sale less 源泉徴収, which was never a receivable" do
    # ¥1,000,000 before tax: 10.21% withheld
    sale = create_revenue(amount: 1_100_000, withholding_tax: 102_100, received_on: Date.new(2025, 6, 1), deposit_account: @bank.account)

    sold, collected = sale.journal_entries.sort_by(&:id)
    assert_equal [ [ "debit", "売掛金", 997_900 ], [ "debit", "事業主貸", 102_100 ], [ "credit", "売上高", 1_100_000 ] ], lines(sold)
    assert_equal [ [ "debit", "普通預金（事業用）", 997_900 ], [ "credit", "売掛金", 997_900 ] ], lines(collected) # 1,100,000 − 102,100
  end

  test "received in cash it goes to 現金, and with no 入金先 to the plain 普通預金" do
    cash = create_revenue(amount: 11_000, received_on: Date.new(2025, 6, 1), deposit_account: book.cash_account)
    plain = create_revenue(amount: 22_000, received_on: Date.new(2025, 6, 1))

    assert_equal [ [ "debit", "現金", 11_000 ], [ "credit", "売掛金", 11_000 ] ], lines(cash.journal_entries.max_by(&:id))
    assert_equal [ [ "debit", "普通預金", 22_000 ], [ "credit", "売掛金", 22_000 ] ], lines(plain.journal_entries.max_by(&:id))
  end

  test "marking a sale received dates it today, into the default bank account; unmarking takes the entry away" do
    sale = create_revenue(amount: 550_000, date: Date.new(2025, 6, 30))

    travel_to Date.new(2025, 8, 5) do
      sale.receive!
    end
    assert_equal [ Date.new(2025, 8, 5), @bank.account ], [ sale.received_on, sale.deposit_account ]
    assert_equal 2, sale.journal_entries.count

    sale.update!(marked_received: false)
    assert_nil sale.received_on
    assert_equal 1, sale.reload.journal_entries.count
  end

  test "a sale paid the following year is collected in that year, once that year exists" do
    sale = create_revenue(amount: 550_000, date: Date.new(2025, 12, 31), received_on: Date.new(2026, 1, 31), deposit_account: @bank.account)
    assert_equal 1, sale.journal_entries.count, "2026 doesn't exist yet: still 売掛金"

    following = book.fiscal_years.create!(year: 2026)

    collected = following.journal_entries.find_by!(source: sale)
    assert_equal Date.new(2026, 1, 31), collected.date
    assert_equal [ [ "debit", "普通預金（事業用）", 550_000 ], [ "credit", "売掛金", 550_000 ] ], lines(collected)

    following.destroy!
    assert_equal 1, sale.reload.journal_entries.count
  end

  test "a sale can't be received before it was made, or into another book's account" do
    early = build_revenue(date: Date.new(2025, 6, 30), received_on: Date.new(2025, 6, 29))
    foreign = build_revenue(received_on: Date.new(2025, 6, 30), deposit_account: create_book.accounts.find_by!(code: "101"))

    assert_equal [ "入金日は売上の日付以降にしてください" ], early.tap(&:valid?).errors[:received_on]
    assert_equal [ "この帳簿の口座を選択してください" ], foreign.tap(&:valid?).errors[:deposit_account]
  end

  test "入金済み as a form sends it: ticked without a date is the day of the sale, unticked clears the date" do
    ticked = create_revenue(date: Date.new(2025, 6, 30), marked_received: true)
    dated = create_revenue(date: Date.new(2025, 6, 30), marked_received: true, received_on: Date.new(2025, 7, 15))
    unticked = create_revenue(date: Date.new(2025, 6, 30), marked_received: false, received_on: Date.new(2025, 7, 15))

    assert_equal [ Date.new(2025, 6, 30), Date.new(2025, 7, 15), nil ], [ ticked, dated, unticked ].map(&:received_on)
  end

  test "a 請求書 registered as a sale starts unreceived, to come into the 振込先 it names" do
    book.create_business_profile!(name: "山田 太郎")
    client = book.clients.create!(name: "株式会社テックコープ")
    invoice = book.documents.new(client: client, issued_on: Date.new(2025, 6, 30), due_on: Date.new(2025, 7, 31), bank_account: @net)
    invoice.lines.build(description: "開発", unit_price: 500_000)
    invoice.save!
    invoice.issue!

    sale = invoice.register_revenue!

    assert_equal [ nil, @net.account ], [ sale.received_on, sale.deposit_account ]
    assert_not sale.overdue?(Date.new(2025, 7, 31))
    assert sale.overdue?(Date.new(2025, 8, 1))

    sale.receive!(on: Date.new(2025, 8, 3))
    assert_not sale.overdue?(Date.new(2025, 8, 4))
    assert_equal [ [ "debit", "普通預金（ネット銀行）", 550_000 ], [ "credit", "売掛金", 550_000 ] ], lines(sale.journal_entries.max_by(&:id))
  end

  # --- 消費税

  test "the 消費税 payment is credited to the default bank account's account" do
    @fiscal_year.update!(consumption_tax_method: :twenty_percent)
    create_revenue(amount: 1_100_000)
    following = book.fiscal_years.create!(year: 2026)

    # 1,100,000 × 10/110 = 100,000; 2割特例: 20,000
    payment = following.journal_entries.find_by!(source: @fiscal_year)
    assert_equal [ [ "debit", "未払金", 20_000 ], [ "credit", "普通預金（事業用）", 20_000 ] ], lines(payment)

    @net.make_default!
    @fiscal_year.save!
    assert_equal [ [ "debit", "未払金", 20_000 ], [ "credit", "普通預金（ネット銀行）", 20_000 ] ], lines(following.journal_entries.find_by!(source: @fiscal_year))
  end

  test "in a book kept since before bank accounts were journal accounts, an earlier 消費税 payment stays on the plain 普通預金" do
    book.update!(bank_ledgers_since: Date.new(2026, 12, 16))
    @fiscal_year.update!(consumption_tax_method: :twenty_percent)
    create_revenue(amount: 1_100_000)
    following = book.fiscal_years.create!(year: 2026, consumption_tax_method: :twenty_percent)
    following.revenues.create!(client_name: "取引先", amount: 2_200_000, date: Date.new(2026, 6, 1))
    after = book.fiscal_years.create!(year: 2027)

    # 2025's, paid 2026-03-31: before that day. 2026's (2,200,000 × 10/110 × 20% = 40,000), paid 2027-03-31: after it.
    assert_equal [ [ "debit", "未払金", 20_000 ], [ "credit", "普通預金", 20_000 ] ], lines(following.journal_entries.find_by!(source: @fiscal_year))
    assert_equal [ [ "debit", "未払金", 40_000 ], [ "credit", "普通預金（事業用）", 40_000 ] ], lines(after.journal_entries.find_by!(source: following))
  end

  test "without bank accounts the 消費税 payment is credited to the plain 普通預金" do
    bare = create_book
    year = bare.fiscal_years.create!(year: 2025, consumption_tax_method: :twenty_percent)
    year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
    following = bare.fiscal_years.create!(year: 2026)

    assert_equal [ [ "debit", "未払金", 20_000 ], [ "credit", "普通預金", 20_000 ] ], lines(following.journal_entries.find_by!(source: year))
  end

  private

  def build_expense(**attributes) = @fiscal_year.expenses.build(description: "経費", amount: 1_000, date: Date.new(2025, 5, 1), **attributes)

  def create_expense(**attributes) = build_expense(**attributes).tap(&:save!)

  def build_revenue(**attributes) = @fiscal_year.revenues.build(client_name: "取引先", amount: 110_000, date: Date.new(2025, 6, 1), **attributes)

  def create_revenue(**attributes) = build_revenue(**attributes).tap(&:save!)

  # Debits first, each side by account code.
  def lines(entry) = entry.lines.sort_by { |line| [ line.side_before_type_cast, line.account.code ] }.map { |line| [ line.side, line.account.name, line.amount ] }
end
