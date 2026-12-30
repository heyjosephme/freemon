# frozen_string_literal: true

require "test_helper"

class JournalEntrySyncTest < ActiveSupport::TestCase
  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2025)
  end

  test "an expense posts its business share to its category's account and the rest to 事業主貸" do
    expense = create_expense(amount: 10_000, business_ratio: 80)

    assert_equal [ [ "debit", "雑費", 8_000 ], [ "debit", "事業主貸", 2_000 ], [ "credit", "普通預金", 10_000 ] ],
                 lines(expense.journal_entries.sole)
  end

  test "水道光熱費 posts to its own account" do
    bill = create_expense(amount: 9_000, category: :utilities, business_ratio: 30)

    assert_equal [ [ "debit", "事業主貸", 6_300 ], [ "debit", "水道光熱費", 2_700 ], [ "credit", "普通預金", 9_000 ] ],
                 lines(bill.journal_entries.sole)
  end

  test "接待交際費 posts to its own account" do
    gift = create_expense(amount: 453_800, category: :entertainment)

    assert_equal [ [ "debit", "接待交際費", 453_800 ], [ "credit", "普通預金", 453_800 ] ], lines(gift.journal_entries.sole)
  end

  test "a 少額特例 asset is written off as 減価償却費 when bought" do
    asset = create_expense(amount: 290_000, kind: :asset, accounting_method: :small_asset_special)

    assert_equal [ [ "debit", "減価償却費", 290_000 ], [ "credit", "普通預金", 290_000 ] ], lines(asset.journal_entries.sole)
  end

  test "a depreciated asset is bought into 工具器具備品, then depreciated in each year, including years created later" do
    pc = create_expense(amount: 500_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4,
                        business_ratio: 80, date: Date.new(2025, 7, 15))

    bought, depreciated = pc.journal_entries.order(:date)
    assert_equal [ [ "debit", "工具器具備品", 500_000 ], [ "credit", "普通預金", 500_000 ] ], lines(bought)
    assert_equal Date.new(2025, 12, 31), depreciated.date
    assert_equal [ [ "debit", "減価償却費", 50_000 ], [ "debit", "事業主貸", 12_500 ], [ "credit", "工具器具備品", 62_500 ] ],
                 lines(depreciated)
    assert_equal 2, pc.journal_entries.count, "no entries yet for years that don't exist"

    following = book.fiscal_years.create!(year: 2026)
    assert_equal [ [ "debit", "減価償却費", 100_000 ], [ "debit", "事業主貸", 25_000 ], [ "credit", "工具器具備品", 125_000 ] ],
                 lines(following.journal_entries.find_by!(source: pc))
  end

  test "a revenue posts 売掛金 against 売上高" do
    revenue = @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))

    assert_equal [ [ "debit", "売掛金", 1_100_000 ], [ "credit", "売上高", 1_100_000 ] ], lines(revenue.journal_entry)
  end

  test "a revenue with 源泉徴収 keeps the full sale and posts the withheld part to 事業主貸" do
    # ¥1,000,000 before tax: 10.21% withheld
    revenue = @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, withholding_tax: 102_100, date: Date.new(2025, 6, 1))

    entry = revenue.journal_entry
    assert_equal [ [ "debit", "売掛金", 997_900 ], [ "debit", "事業主貸", 102_100 ], [ "credit", "売上高", 1_100_000 ] ], lines(entry)
    assert_equal entry.total_debits, entry.total_credits

    revenue.update!(withholding_tax: 0)
    assert_equal [ [ "debit", "売掛金", 1_100_000 ], [ "credit", "売上高", 1_100_000 ] ], lines(revenue.reload.journal_entry)
  end

  test "accrued 消費税 posts 租税公課 against 未払金 at year-end and follows the year's sales" do
    revenue = @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))

    accrual = JournalEntry.where(source: @fiscal_year).sole
    assert_equal Date.new(2025, 12, 31), accrual.date
    assert_equal [ [ "debit", "租税公課", 20_000 ], [ "credit", "未払金", 20_000 ] ], lines(accrual) # 100,000 × 20%

    revenue.update!(amount: 2_200_000)
    assert_equal [ [ "debit", "租税公課", 40_000 ], [ "credit", "未払金", 40_000 ] ], lines(JournalEntry.where(source: @fiscal_year).sole)

    revenue.destroy!
    assert_empty JournalEntry.where(source: @fiscal_year)
  end

  test "the accrued 消費税 is settled from the bank on 3/31 once the following year exists" do
    @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
    following = book.fiscal_years.create!(year: 2026)

    payment = following.journal_entries.find_by!(source: @fiscal_year)
    assert_equal Date.new(2026, 3, 31), payment.date
    assert_equal [ [ "debit", "未払金", 20_000 ], [ "credit", "普通預金", 20_000 ] ], lines(payment)
    assert_equal 2, JournalEntry.where(source: @fiscal_year).count
  end

  test "switching to 納付時 moves the 租税公課 into the following year" do
    @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
    following = book.fiscal_years.create!(year: 2026)

    @fiscal_year.update!(consumption_tax_timing: :when_paid)

    payment = JournalEntry.where(source: @fiscal_year).sole
    assert_equal following, payment.fiscal_year
    assert_equal [ [ "debit", "租税公課", 20_000 ], [ "credit", "普通預金", 20_000 ] ], lines(payment)

    @fiscal_year.update!(consumption_tax_timing: :accrued)
    assert_equal [ @fiscal_year, following ], JournalEntry.where(source: @fiscal_year).order(:date).map(&:fiscal_year)
  end

  test "deleting the following year, which holds only the payment of this year's 消費税, removes that entry and leaves the accrual" do
    @fiscal_year.update!(consumption_tax_method: :standard)
    @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
    following = book.fiscal_years.create!(year: 2026)
    assert_equal %w[consumption_tax_accrual consumption_tax_payment], JournalEntry.where(source: @fiscal_year).order(:date).map(&:role)

    following.destroy!
    assert_equal %w[consumption_tax_accrual], JournalEntry.where(source: @fiscal_year).map(&:role)
  end

  test "lump-sum assets post to 一括償却資産 and software to ソフトウェア" do
    lump = create_expense(amount: 150_000, kind: :asset, accounting_method: :lump_sum_3_year)
    software = create_expense(amount: 500_000, category: :software, kind: :asset, accounting_method: :normal_depreciation, useful_life: 5)

    assert_equal "一括償却資産", purchase_account(lump)
    assert_equal "ソフトウェア", purchase_account(software)
  end

  test "deleting an asset removes its entries in every year" do
    book.fiscal_years.create!(year: 2026)
    pc = create_expense(amount: 500_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4)

    assert_difference -> { JournalEntry.count }, -3 do
      pc.destroy
    end
  end

  # --- posting by comparison: a save touches only the entries it changes

  test "saving a record again leaves its entries, and the year's 消費税, exactly as they were" do
    book.fiscal_years.create!(year: 2026)
    @fiscal_year.update!(consumption_tax_method: :standard)
    sale = @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1), received_on: Date.new(2025, 7, 31))
    pc = create_expense(amount: 500_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4, invoice_eligible: true)
    before = snapshot
    assert_equal 7, before.size # sale and collection, purchase and two years' depreciation, 消費税 accrued and paid

    travel 1.day do
      sale.save!
      pc.update!(payee: "パソコン店", purchase_channel: :online) # nothing the journal shows
      @fiscal_year.save!
      JournalEntrySync.sync(sale)
    end

    assert_equal before, snapshot
  end

  test "a correction keeps the entry and rewrites what differs" do
    expense = create_expense(amount: 10_000, business_ratio: 80)
    entry = expense.journal_entries.sole
    posted_at = entry.created_at

    travel 1.day do
      expense.update!(amount: 12_000, description: "机")
    end

    assert_equal entry, expense.journal_entries.sole
    entry.reload
    assert_equal "経費: 机", entry.description
    assert_equal [ [ "debit", "雑費", 9_600 ], [ "debit", "事業主貸", 2_400 ], [ "credit", "普通預金", 12_000 ] ], lines(entry)
    assert_equal posted_at, entry.created_at
    assert_operator entry.updated_at, :>, posted_at
    assert_equal %w[debit debit credit], entry.lines.order(:id).map(&:side), "the lines are in the order of a first posting"
  end

  test "new amounts are saved even when the clock hasn't moved since the entry was posted" do
    freeze_time do
      @fiscal_year.update!(consumption_tax_method: :standard)
      @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
      expense = create_expense(amount: 10_000, business_ratio: 80)
      entry, accrual = expense.journal_entries.sole, JournalEntry.where(source: @fiscal_year).sole

      expense.update!(amount: 12_000)
      @fiscal_year.revenues.create!(client_name: "取引先", amount: 2_200_000, date: Date.new(2025, 7, 1))

      [ entry, accrual ].each(&:reload)
      assert_equal [ [ "debit", "雑費", 9_600 ], [ "debit", "事業主貸", 2_400 ], [ "credit", "普通預金", 12_000 ] ], lines(entry)
      assert_equal [ [ "debit", "租税公課", 300_000 ], [ "credit", "未払金", 300_000 ] ], lines(accrual) # 3,300,000 × 10 / 110
      [ entry, accrual ].each do |posted|
        assert_equal posted.created_at, posted.updated_at, "the clock stood still"
        assert_operator posted.total_debits, :>, 0
        assert_equal posted.total_debits, posted.total_credits
      end
    end
  end

  test "a new 摘要 alone leaves the lines as they are" do
    expense = create_expense(amount: 10_000)
    line_ids = expense.journal_entries.sole.lines.order(:id).ids

    expense.update!(description: "机")

    assert_equal "経費: 机", expense.journal_entries.sole.description
    assert_equal line_ids, expense.journal_entries.sole.lines.order(:id).ids
  end

  test "another sale moves the year's 消費税 without replacing its entry" do
    @fiscal_year.update!(consumption_tax_method: :standard)
    @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
    accrual = JournalEntry.where(source: @fiscal_year).sole

    @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 7, 1))

    assert_equal accrual, JournalEntry.where(source: @fiscal_year).sole
    assert_equal [ [ "debit", "租税公課", 200_000 ], [ "credit", "未払金", 200_000 ] ], lines(accrual.reload) # 2,200,000 × 10 / 110
  end

  test "each entry has its role, and a manual entry has none" do
    book.fiscal_years.create!(year: 2026)
    @fiscal_year.update!(consumption_tax_method: :standard)
    sale = @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1), received_on: Date.new(2025, 7, 31))
    pc = create_expense(amount: 500_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4)
    manual = @fiscal_year.journal_entries.create!(date: Date.new(2025, 1, 5), description: "振替", lines_attributes: [
      { account: account("101"), side: :debit, amount: 1_000 }, { account: account("102"), side: :credit, amount: 1_000 }
    ])

    assert_equal %w[sale collection], sale.journal_entries.order(:id).map(&:role)
    assert_equal %w[payment depreciation:2025 depreciation:2026], pc.journal_entries.order(:date).map(&:role)
    assert_equal %w[consumption_tax_accrual consumption_tax_payment], JournalEntry.where(source: @fiscal_year).order(:date).map(&:role)
    assert_nil manual.role
  end

  test "an entry that is no longer wanted is deleted, and the others stay" do
    sale = @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1), received_on: Date.new(2025, 7, 31))
    posted, collected = sale.journal_entries.order(:id).to_a

    sale.update!(received_on: nil)
    assert_equal [ posted ], sale.journal_entries.to_a
    assert_not JournalEntry.exists?(collected.id)

    pc = create_expense(amount: 500_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4)
    bought = pc.journal_entries.find_by!(role: "payment")
    pc.update!(amount: 90_000, accounting_method: :immediate_expense)
    assert_equal [ bought ], pc.journal_entries.to_a, "the purchase became the expense; the depreciation went"
  end

  test "a collection that moves to another year stays the same entry" do
    following = book.fiscal_years.create!(year: 2026)
    sale = @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 12, 20), received_on: Date.new(2025, 12, 25))
    collected = sale.journal_entries.find_by!(role: "collection")

    sale.update!(received_on: Date.new(2026, 1, 31))

    assert_equal collected, sale.journal_entries.find_by!(role: "collection")
    assert_equal [ following, Date.new(2026, 1, 31) ], collected.reload.then { |entry| [ entry.fiscal_year, entry.date ] }
  end

  test "an entry from before roles is adopted when it is what would be posted" do
    expense = create_expense(amount: 10_000)
    entry = expense.journal_entries.sole
    entry.update_columns(role: nil)
    before = snapshot

    travel(1.day) { expense.save! }

    assert_equal "payment", entry.reload.role
    entry.update_columns(role: nil)
    assert_equal before, snapshot, "nothing but the role was written"
  end

  test "an entry from before roles that isn't what would be posted is replaced, as every entry used to be" do
    expense = create_expense(amount: 10_000)
    old = expense.journal_entries.sole
    old.update_columns(role: nil, description: "経費: むかしの摘要")

    expense.save!

    entry = expense.journal_entries.sole
    assert_not_equal old, entry
    assert_equal [ "payment", "経費: 設備" ], [ entry.role, entry.description ]
    assert_equal [ [ "debit", "雑費", 10_000 ], [ "credit", "普通預金", 10_000 ] ], lines(entry)
  end

  private

  # Every entry and line of the book, with its timestamps.
  def snapshot
    book.journal_entries.includes(:lines).order(:id).map do |entry|
      [ entry.attributes, entry.lines.sort_by(&:id).map(&:attributes) ]
    end
  end

  def account(code) = book.accounts.find_by!(code: code)

  def create_expense(**attributes)
    @fiscal_year.expenses.create!({ description: "設備", amount: 10_000, category: :other, date: Date.new(2025, 7, 1) }.merge(attributes))
  end

  # Debits first, larger amounts first.
  def lines(entry)
    entry.lines.includes(:account).sort_by { |line| [ line.credit? ? 1 : 0, -line.amount ] }.map { |line| [ line.side, line.account.name, line.amount ] }
  end

  def purchase_account(asset)
    asset.journal_entries.order(:date).first.lines.find(&:debit?).account.name
  end
end
