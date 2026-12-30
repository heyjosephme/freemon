# frozen_string_literal: true

require "test_helper"

# 期首残高: the opening amounts of the book's earliest year, kept as one
# 開始仕訳 on its January 1st, and what the 貸借対照表 makes of them.
class OpeningBalancesTest < ActiveSupport::TestCase
  setup do
    book.update!(cash_managed: true) # most of these open with 現金; the tests of the setting turn it off
    @fiscal_year = book.fiscal_years.create!(year: 2025, consumption_tax_method: :twenty_percent)
    @bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567")
    @net = book.bank_accounts.create!(bank_name: "ネット銀行", number: "7654321")
  end

  test "every balance-sheet account can open with a balance, except 事業主貸 and 事業主借" do
    balances = OpeningBalances.new(book)

    assert_equal %w[101 102 102-1 102-2 103 150 151 152], balances.assets.map(&:code)
    assert_equal %w[201 202], balances.liabilities.map(&:code)
    assert_equal [ @fiscal_year, Date.new(2025, 1, 1), 0 ], [ balances.fiscal_year, balances.date, balances.capital ]
    assert_not balances.any?
  end

  test "a book that doesn't manage cash isn't asked for 現金, unless it already opens with some" do
    book.update!(cash_managed: false)
    assert_equal %w[102 102-1 102-2 103 150 151 152], OpeningBalances.new(book).assets.map(&:code)

    # Typed in while the setting was on: it stays on the page, and is saved again with the rest.
    book.update!(cash_managed: true)
    save_balances("101" => "30000", "102" => "10000")
    book.update!(cash_managed: false)

    balances = OpeningBalances.new(book)
    assert_equal "101", balances.assets.first.code
    assert_equal 30_000, balances.amount_for(book.cash_account)
    assert_equal 40_000, balances.capital

    # Cleared, it leaves the page.
    save_balances("101" => "", "102" => "10000")
    assert_not_includes OpeningBalances.new(book).assets.map(&:code), "101"
    assert_equal 10_000, OpeningBalances.new(book).capital
  end

  test "a 現金 amount sent for a book that doesn't manage cash is ignored" do
    book.update!(cash_managed: false)

    assert OpeningBalances.new(book).save(book.cash_account.id.to_s => "30000")
    assert_nil book.reload.opening_entry
  end

  test "saving posts one opening entry on January 1st, with 元入金 as the difference" do
    balances = save_balances("102-1" => "1200000", "102-2" => "300000", "101" => "30000", "103" => "550000", "202" => "80000")

    entry = book.opening_entry
    assert_equal [ @fiscal_year, Date.new(2025, 1, 1), "開始仕訳（期首残高）" ], [ entry.fiscal_year, entry.date, entry.description ]
    assert_not entry.manual?
    # 1,200,000 + 300,000 + 30,000 + 550,000 − 80,000 = 2,000,000
    assert_equal [ [ "debit", "現金", 30_000 ], [ "debit", "普通預金（事業用）", 1_200_000 ], [ "debit", "普通預金（ネット銀行）", 300_000 ],
                   [ "debit", "売掛金", 550_000 ], [ "credit", "未払金", 80_000 ], [ "credit", "元入金", 2_000_000 ] ], lines(entry)
    assert_equal 2_000_000, balances.capital
    assert_equal 1_200_000, OpeningBalances.new(book).amount_for(@bank.account) # read back from the entry
  end

  test "saving again replaces the entry; all blank removes it" do
    save_balances("101" => "30000")
    save_balances("101" => "50000", "102" => "10000")

    assert_equal [ [ "debit", "現金", 50_000 ], [ "debit", "普通預金", 10_000 ], [ "credit", "元入金", 60_000 ] ], lines(book.opening_entry)
    assert_equal 1, book.journal_entries.where(source_type: "Book").count

    save_balances({})
    assert_nil book.reload.opening_entry
  end

  test "owing more than is owned opens with a negative 元入金" do
    balances = save_balances("101" => "10000", "202" => "50000")

    assert_equal(-40_000, balances.capital)
    assert_equal [ [ "debit", "現金", 10_000 ], [ "debit", "元入金", 40_000 ], [ "credit", "未払金", 50_000 ] ], lines(book.opening_entry)
  end

  test "an amount that isn't a whole number of yen saves nothing and is handed back" do
    save_balances("101" => "30000")
    balances = OpeningBalances.new(book)
    cash = book.cash_account

    assert_not balances.save(cash.id.to_s => "-5", @bank.account.id.to_s => "100")
    assert_equal({ cash.id => "-5" }, balances.invalid)
    assert_equal [ [ "debit", "現金", 30_000 ], [ "credit", "元入金", 30_000 ] ], lines(book.reload.opening_entry)
    assert_not OpeningBalances.new(book).save(cash.id.to_s => "1.5")
    assert_not OpeningBalances.new(book).save(cash.id.to_s => "１２３")
  end

  test "another book's account ids are ignored" do
    other = create_book.accounts.find_by!(code: "101")

    assert OpeningBalances.new(book).save(other.id.to_s => "999")
    assert_nil book.reload.opening_entry
  end

  test "when an earlier year is created the entry moves to it; when the earliest year is deleted, to the next" do
    save_balances("101" => "30000")

    earlier = book.fiscal_years.create!(year: 2024)
    assert earlier.took_opening_balances
    assert_equal [ earlier, Date.new(2024, 1, 1) ], book.reload.opening_entry.then { |entry| [ entry.fiscal_year, entry.date ] }
    assert_not book.fiscal_years.create!(year: 2026).took_opening_balances # a later year changes nothing

    earlier.destroy!
    assert_equal [ @fiscal_year, Date.new(2025, 1, 1) ], book.reload.opening_entry.then { |entry| [ entry.fiscal_year, entry.date ] }
    assert_equal [ [ "debit", "現金", 30_000 ], [ "credit", "元入金", 30_000 ] ], lines(book.opening_entry)
  end

  test "only the earliest year says it is" do
    later = book.fiscal_years.create!(year: 2026)

    assert_equal [ true, false ], [ @fiscal_year, later ].map(&:earliest?)
  end

  # --- the 貸借対照表

  # Everything that moves money, in a book that opened with balances: sales
  # received into a bank account, in cash, the following year and not at all,
  # one with 源泉徴収; expenses from each 支払元 and from none, with 家事按分; an
  # asset of each kind; 消費税 accrued and paid. Two years, so that the second
  # carries the first over.
  test "資産 = 負債 + 純資産, in a year with opening balances and in the year after" do
    save_balances("102-1" => "1200000", "102-2" => "300000", "101" => "30000", "103" => "550000", "202" => "80000")
    cash, owner = book.cash_account, book.owner_account

    sale(1_100_000, "2025-03-31", received_on: "2025-04-30", deposit_account: @bank.account)
    sale(1_100_000, "2025-06-30", withholding_tax: 102_100, received_on: "2025-07-31", deposit_account: @net.account)
    sale(33_000, "2025-08-10", received_on: "2025-08-10", deposit_account: cash)
    sale(550_000, "2025-11-30", received_on: "2026-01-05", deposit_account: @bank.account) # paid the following year
    sale(220_000, "2025-12-20")                                                          # not paid yet
    expense(120_000, "2025-01-10", category: :office, business_ratio: 50, payment_account: @bank.account)
    expense(86_880, "2025-02-01", category: :software, payment_account: @net.account)
    expense(2_400, "2025-05-15", payment_account: cash)
    expense(18_000, "2025-10-03", category: :entertainment, payment_account: owner)
    expense(5_000, "2025-10-20") # no 支払元: the plain 普通預金
    expense(298_000, "2025-03-01", kind: :asset, accounting_method: :small_asset_special, useful_life: 4, business_ratio: 80, payment_account: @bank.account)
    expense(480_000, "2025-06-10", kind: :asset, accounting_method: :normal_depreciation, useful_life: 5, category: :equipment, payment_account: owner)
    expense(148_000, "2025-09-05", kind: :asset, accounting_method: :lump_sum_3_year, category: :equipment, payment_account: @net.account)

    first = balance_sheet(@fiscal_year)

    # 売上 3,003,000, its 消費税 273,000, of which 2割 is paid: 54,600 (未払金, with the 80,000 it opened with).
    assert_equal 134_600, first.fetch("202 未払金")
    # 550,000 it opened with, + 550,000 (November, paid in January) + 220,000 (December, unpaid).
    assert_equal 1_320_000, first.fetch("103 売掛金")
    # 1,200,000 + 1,100,000 received − 120,000 − 298,000.
    assert_equal 1_882_000, first.fetch("102-1 普通預金（事業用）")
    # 300,000 + 997,900 (1,100,000 − 102,100) − 86,880 − 148,000.
    assert_equal 1_063_020, first.fetch("102-2 普通預金（ネット銀行）")
    assert_equal 60_600, first.fetch("101 現金") # 30,000 + 33,000 − 2,400
    assert_equal(-5_000, first.fetch("102 普通預金"))
    assert_equal 498_000, first.fetch("290 事業主借") # 18,000 + 480,000
    assert_equal 2_000_000, first.fetch("元入金（期首）") # the opening balances' own
    assert_equal first.fetch("資産合計"), first.fetch("負債・資本合計")
    assert_includes first.fetch(:text), "資産 = 負債 + 資本 ✓"

    # The year after: the November sale is collected, the 消費税 paid, one more sale and expense.
    following = book.fiscal_years.create!(year: 2026, consumption_tax_method: :twenty_percent)
    sale(1_100_000, "2026-02-28", fiscal_year: following, received_on: "2026-03-31", deposit_account: @bank.account)
    expense(30_000, "2026-04-01", fiscal_year: following, payment_account: @bank.account)

    second = balance_sheet(following)

    assert_equal 770_000, second.fetch("103 売掛金") # 1,320,000 − 550,000 collected in January
    # 1,882,000 + 550,000 + 1,100,000 − 30,000 − 54,600 (2025's 消費税, paid from the default bank account).
    assert_equal 3_447_400, second.fetch("102-1 普通預金（事業用）")
    assert_equal 100_000, second.fetch("202 未払金") # 80,000 still owed from the opening + 2026's own 20,000
    assert_nil second["290 事業主借"] # closed into 元入金 at the year end
    # 元入金 = 2,000,000 + 2025's income + its 事業主借 − its 事業主貸, which is what 2025 ended with:
    assert_equal first.fetch("資産合計") - first.fetch("負債合計") - first.fetch("190 事業主貸") + first.fetch("290 事業主借"), second.fetch("元入金（期首）")
    assert_equal second.fetch("資産合計"), second.fetch("負債・資本合計")
    assert_includes second.fetch(:text), "資産 = 負債 + 資本 ✓"

    # And year by year, the journal itself balances.
    book.journal_entries.includes(:lines).each { |entry| assert_equal entry.total_debits, entry.total_credits }
  end

  test "without opening balances 元入金 starts at zero, as before" do
    sale(110_000, "2025-03-31", received_on: "2025-03-31")

    sheet = balance_sheet(@fiscal_year)

    assert_equal 0, sheet.fetch("元入金（期首）")
    assert_equal 110_000, sheet.fetch("102 普通預金")
    assert_equal sheet.fetch("資産合計"), sheet.fetch("負債・資本合計")
  end

  test "saving the same amounts leaves the 開始仕訳 as it was, and new amounts correct the same entry" do
    save_balances("102" => "10000", "202" => "4000")
    entry = book.opening_entry
    posted = [ entry.attributes, entry.lines.order(:id).map(&:attributes) ]
    assert_equal "opening", entry.role

    travel(1.day) { save_balances("102" => "10000", "202" => "4000") }
    assert_equal posted, [ book.opening_entry.attributes, book.opening_entry.lines.order(:id).map(&:attributes) ]

    save_balances("102" => "25000", "202" => "4000")
    assert_equal entry, book.opening_entry
    assert_equal [ %w[debit 102 25000], %w[credit 202 4000], %w[credit 300 21000] ],
                 book.opening_entry.lines.order(:id).map { |line| [ line.side, line.account.code, line.amount.to_s ] }

    save_balances("102" => "", "202" => "")
    assert_nil book.opening_entry
  end

  private

  # By account code, as the form sends them: { account id => text }.
  def save_balances(by_code)
    balances = OpeningBalances.new(book)
    assert balances.save(by_code.to_h { |code, amount| [ book.accounts.find_by!(code: code).id.to_s, amount ] })
    book.reload
    balances
  end

  def sale(amount, date, fiscal_year: @fiscal_year, **attributes)
    attributes[:received_on] &&= Date.iso8601(attributes[:received_on])
    fiscal_year.revenues.create!(client_name: "取引先", amount: amount, date: Date.iso8601(date), **attributes)
  end

  def expense(amount, date, fiscal_year: @fiscal_year, **attributes)
    fiscal_year.expenses.create!(description: "経費", amount: amount, date: Date.iso8601(date), **attributes)
  end

  # The page's rows as { label => yen }, with its whole text under :text.
  def balance_sheet(fiscal_year)
    html = Nokogiri::HTML5.fragment(ApplicationController.render(Views::FiscalYears::BalanceSheet.new(fiscal_year: fiscal_year), layout: false))
    rows = html.css("div.flex.justify-between.items-center.py-2").to_h do |row|
      label, amount = row.element_children.map { |cell| cell.text.strip }
      [ label, amount.delete("¥,").to_i ]
    end
    rows.merge(text: html.text)
  end

  # Debits first, each side by account code.
  def lines(entry) = entry.lines.sort_by { |line| [ line.side_before_type_cast, line.account.code ] }.map { |line| [ line.side, line.account.name, line.amount ] }
end
