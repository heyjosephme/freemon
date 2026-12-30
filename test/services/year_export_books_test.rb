# frozen_string_literal: true

require "test_helper"
require "support/zip_helper"

# The books in the year's ZIP: 仕訳帳.csv with each entry's 伝票番号 and 入力日,
# 総勘定元帳.csv closing where the 貸借対照表 does, and 訂正削除履歴.csv, what
# was corrected and deleted.
class YearExportBooksTest < ActiveSupport::TestCase
  include ZipHelper

  setup do
    @year = book.fiscal_years.create!(year: 2026)
    user.update!(display_name: "山田")
  end

  # --- 仕訳帳.csv

  test "仕訳帳.csv has each entry's 伝票番号 and 入力日, and who was paid or billed; an entry from before the history has no 入力日" do
    expense = create_expense(description: "机", payee: "家具のサンプル")
    sale = @year.revenues.create!(client_name: "サンプル株式会社", amount: 110_000, date: Date.new(2026, 3, 31), received_on: Date.new(2026, 4, 30))
    manual = manual_entry
    old = entry_from_before_the_history

    rows = csv_rows(export, "仕訳帳.csv")

    assert_equal %w[伝票番号 入力日 日付 摘要 支払先・取引先 借方科目 借方金額 貸方科目 貸方金額], rows.first.keys
    assert_not_includes rows.first.keys, "仕訳ID"
    by_number = rows.group_by { |row| row["伝票番号"].to_i }
    assert_equal @year.journal_entries.pluck(:number).sort, by_number.keys.sort
    assert_equal [ Date.current.iso8601, "家具のサンプル" ], by_number.fetch(expense.journal_entries.sole.number).first.values_at("入力日", "支払先・取引先")
    assert_equal [ [ "売上: サンプル株式会社", "サンプル株式会社" ], [ "入金: サンプル株式会社", "サンプル株式会社" ] ],
                 sale.journal_entries.order(:id).map { |entry| by_number.fetch(entry.number).first.values_at("摘要", "支払先・取引先") }
    assert_equal [ Date.current.iso8601, nil ], by_number.fetch(manual.number).first.values_at("入力日", "支払先・取引先")
    assert_equal [ nil, "むかしの仕訳" ], by_number.fetch(old.number).first.values_at("入力日", "摘要"), "empty, not a made-up date"
  end

  test "a 支払先 that starts like a formula is made safe in the books too" do
    create_expense(description: "=1+1", payee: "@SUM(A1)")

    rows = csv_rows(export, "仕訳帳.csv")
    assert_equal [ "経費: =1+1", "'@SUM(A1)" ], rows.first.values_at("摘要", "支払先・取引先")
    assert_equal "経費: =1+1", csv_rows(export, "総勘定元帳.csv").first["摘要"]
  end

  # --- 総勘定元帳.csv

  test "総勘定元帳.csv: every account's last 残高 is the 貸借対照表's, in a second and a third year" do
    first, second, third = three_years_of_books

    [ first, second, third ].each do |fiscal_year|
      rows = csv_rows(export(fiscal_year), "総勘定元帳.csv")
      report = BalanceSheetReport.new(fiscal_year)
      assert_equal %w[勘定科目コード 勘定科目 伝票番号 入力日 日付 摘要 相手方勘定科目 借方金額 貸方金額 残高], rows.first.keys
      assert_equal rows.map { |row| row["勘定科目コード"] }.uniq.sort, rows.map { |row| row["勘定科目コード"] }.uniq, "account after account, by code"

      closing = rows.group_by { |row| row["勘定科目コード"] }.transform_values { |of_the_account| of_the_account.last["残高"].to_i }
      book.accounts.select { |account| account.asset? || account.liability? }.each do |account|
        assert_equal report.closing_balance(account), closing.fetch(account.code, 0), "#{fiscal_year.year} #{account.code}"
      end
      assert_equal report.opening_capital, closing.fetch("300"), "#{fiscal_year.year} 元入金"
      assert_equal report.total_assets, book.accounts.select(&:asset?).sum { |account| closing.fetch(account.code, 0) }
      # Each row's 残高 follows from the one before it.
      rows.group_by { |row| row["勘定科目コード"] }.each do |code, of_the_account|
        account = book.accounts.find_by!(code: code)
        of_the_account.each_cons(2) do |before, row|
          moved = row["借方金額"].to_i - row["貸方金額"].to_i
          assert_equal before["残高"].to_i + (account.debit_normal? ? moved : -moved), row["残高"].to_i, "#{fiscal_year.year} #{code} #{row["伝票番号"]}"
        end
      end
    end
  end

  test "総勘定元帳.csv: 前期繰越 where there is one, 相手方勘定科目 or 諸口, and an account that only carries a balance over" do
    first, second, = three_years_of_books

    in_the_first = csv_rows(export(first), "総勘定元帳.csv")
    assert_empty in_the_first.select { |row| row["摘要"] == "前期繰越" }, "nothing is brought into the book's first year"

    rows = csv_rows(export(second), "総勘定元帳.csv")
    bank = rows.select { |row| row["勘定科目コード"] == "102" }
    assert_equal [ "普通預金", nil, nil, "2026-01-01", "前期繰越", nil, nil, nil ], bank.first.values_at("勘定科目", "伝票番号", "入力日", "日付", "摘要", "相手方勘定科目", "借方金額", "貸方金額")
    assert_equal BalanceSheetReport.new(first).closing_balance(account("102")), bank.first["残高"].to_i
    rent = bank.find { |row| row["摘要"] == "経費: 家賃" }
    assert_equal [ "諸口", nil, "120000" ], rent.values_at("相手方勘定科目", "借方金額", "貸方金額") # 地代家賃 and 事業主貸
    assert_equal "事業主借", rows.find { |row| row["勘定科目コード"] == "507" }["相手方勘定科目"]
    assert_equal [ [ "買掛金", "前期繰越", "30000" ] ], rows.select { |row| row["勘定科目コード"] == "201" }.map { |row| row.values_at("勘定科目", "摘要", "残高") }
    assert_empty rows.select { |row| row["勘定科目コード"] == "101" }, "an account with nothing has no rows"
  end

  # --- 訂正削除履歴.csv

  test "訂正削除履歴.csv has no baseline and no first version: a year nothing was changed in has only its headings" do
    create_expense
    manual_entry
    entry_from_before_the_history

    assert_equal "対象,伝票番号,勘定科目コード,記録日時,区分,理由,入力者,項目,変更前,変更後",
                 export.fetch("訂正削除履歴.csv").force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF").strip
    assert_equal 0, YearExport.new(@year).summary.history_rows
  end

  test "a correction is a row per item that changed, with before and after, the reason and who" do
    expense = create_expense(description: "設備", amount: 10_000)
    as_the_user { expense.update!(description: "机", amount: 12_000, date: Date.new(2026, 7, 2)) }
    number = expense.journal_entries.sole.number.to_s

    rows = history
    assert_equal [ [ "仕訳", number, nil, "訂正", "経費の変更", "山田" ] ], rows.map { |row| row.values_at("対象", "伝票番号", "勘定科目コード", "区分", "理由", "入力者") }.uniq
    assert_match(/\A\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\z/, rows.first["記録日時"])
    assert_equal [ [ "日付", "2026-07-01", "2026-07-02" ], [ "摘要", "経費: 設備", "経費: 机" ],
                   [ "借方 510 雑費", "10000", "12000" ], [ "貸方 102 普通預金", "10000", "12000" ] ], rows.map { |row| row.values_at("項目", "変更前", "変更後") }
    assert_equal 4, YearExport.new(@year).summary.history_rows
  end

  test "a line that was added has no 変更前, one that was removed no 変更後" do
    expense = create_expense(amount: 10_000, business_ratio: 100)
    expense.update!(business_ratio: 80)
    expense.update!(business_ratio: 100)

    added, removed = history.each_slice(2).to_a # two rows for each of the two corrections, in the order they were made
    assert_equal [ [ "借方 510 雑費", "10000", "8000" ], [ "借方 190 事業主貸", nil, "2000" ] ], added.map { |row| row.values_at("項目", "変更前", "変更後") }
    assert_equal [ [ "借方 510 雑費", "8000", "10000" ], [ "借方 190 事業主貸", "2000", nil ] ], removed.map { |row| row.values_at("項目", "変更前", "変更後") }
  end

  test "a deletion tells each item as it last was in 変更前, and nothing in 変更後" do
    expense = create_expense(description: "消した経費", amount: 10_000, business_ratio: 80)
    number = expense.journal_entries.sole.number.to_s
    as_the_user { expense.destroy! }

    rows = history
    assert_equal [ [ "仕訳", number, "削除", "経費の削除", "山田" ] ], rows.map { |row| row.values_at("対象", "伝票番号", "区分", "理由", "入力者") }.uniq
    assert_equal [ [ "日付", "2026-07-01", nil ], [ "年度", "2026", nil ], [ "摘要", "経費: 消した経費", nil ],
                   [ "借方 510 雑費", "8000", nil ], [ "借方 190 事業主貸", "2000", nil ], [ "貸方 102 普通預金", "10000", nil ] ],
                 rows.map { |row| row.values_at("項目", "変更前", "変更後") }
    assert_empty csv_rows(export, "仕訳帳.csv"), "it is in the history and no longer in the 仕訳帳"
  end

  test "入力者 is the display name, 利用者 without one, empty when nobody was signed in, and never the address" do
    expense = create_expense(amount: 10_000)
    as_the_user { expense.update!(amount: 11_000) }
    expense.update!(amount: 12_000) # a task, a console: nobody
    assert_equal [ "山田", "" ], history.map { |row| row["入力者"].to_s }.uniq

    user.update!(display_name: nil)
    entries = export
    assert_equal [ "利用者", "" ], csv_rows(entries, "訂正削除履歴.csv").map { |row| row["入力者"].to_s }.uniq
    entries.each_value { |content| assert_not_includes content.dup.force_encoding(Encoding::UTF_8), user.email_address }
  end

  test "an entry that left the year, by moving or with its year's deletion, is in the year it left; one that came is in the year it came to" do
    following = book.fiscal_years.create!(year: 2027)
    sale = @year.revenues.create!(client_name: "取引先", amount: 110_000, date: Date.new(2026, 12, 20), received_on: Date.new(2026, 12, 25))
    collection = sale.journal_entries.find_by!(role: "collection").number.to_s
    sale.update!(received_on: Date.new(2027, 1, 31)) # the collection moves to 2027

    moved = [ [ "日付", "2026-12-25", "2027-01-31" ], [ "年度", "2026", "2027" ] ]
    assert_equal moved, history.select { |row| row["伝票番号"] == collection }.map { |row| row.values_at("項目", "変更前", "変更後") }
    assert_equal moved, history(following).select { |row| row["伝票番号"] == collection }.map { |row| row.values_at("項目", "変更前", "変更後") }

    # 2027 holds only that collection; deleted, the entry goes with it and 2026's history doesn't change.
    sale.update!(received_on: nil)
    in_2026 = history
    assert_equal [ "訂正", "削除" ], history(following).select { |row| row["伝票番号"] == collection }.map { |row| row["区分"] }.uniq
    following.destroy!
    assert_equal in_2026, history
  end

  test "account changes: every change since January 1st of the year to an account the year uses, and no other" do
    create_expense(amount: 10_000)                 # 2026 uses 510 雑費 and 102 普通預金
    later = book.fiscal_years.create!(year: 2027)  # nothing recorded since its January 1st: that is in the future
    later.expenses.create!(description: "来年の経費", amount: 1_000, date: Date.new(2027, 1, 10))
    as_the_user { account("510").update!(name: "その他の経費", account_type: :asset) }
    account("510").update!(name_en: "Other")       # display only: no version
    account("503").update!(name: "通信・ネット費")  # not used by 2026

    rows = history
    assert_equal [ [ "勘定科目", nil, "510", "訂正", "手入力", "山田" ] ], rows.map { |row| row.values_at("対象", "伝票番号", "勘定科目コード", "区分", "理由", "入力者") }.uniq
    assert_equal [ [ "科目名", "雑費", "その他の経費" ], [ "区分", "費用", "資産" ] ], rows.map { |row| row.values_at("項目", "変更前", "変更後") }
    assert_empty history(later), "a change recorded before the year began is the earlier year's"
  ensure
    book.accounts.find_by(code: "510")&.update!(account_type: :expense)
  end

  test "the history of another book is never in the file" do
    theirs = create_book.fiscal_years.create!(year: 2026)
    expense = theirs.expenses.create!(description: "他人の経費", amount: 10_000, date: Date.new(2026, 7, 1))
    expense.update!(amount: 12_000)
    theirs.book.accounts.find_by!(code: "510").update!(name: "他人の科目")
    create_expense

    entries = export
    assert_empty csv_rows(entries, "訂正削除履歴.csv")
    entries.each_value { |content| assert_no_match(/他人/, content.dup.force_encoding(Encoding::UTF_8)) }
    assert_equal 3, csv_rows(export(theirs), "訂正削除履歴.csv").size, "it is in their own: two amounts and a name"
  end

  private

  def create_expense(**attributes)
    @year.expenses.create!({ description: "設備", amount: 10_000, category: :other, date: Date.new(2026, 7, 1) }.merge(attributes))
  end

  def account(code) = book.accounts.find_by!(code: code)

  def manual_entry
    @year.journal_entries.create!(date: Date.new(2026, 2, 28), description: "振替", lines_attributes: [
      { account: account("101"), side: :debit, amount: 1_000 }, { account: account("102"), side: :credit, amount: 1_000 }
    ])
  end

  def as_the_user
    LedgerHistory.actor = user
    yield
  ensure
    LedgerHistory.actor = nil
  end

  def export(fiscal_year = @year)
    io = YearExport.new(fiscal_year, files: false).to_io
    unzip(io.read)
  ensure
    io&.close
  end

  def history(fiscal_year = @year) = csv_rows(export(fiscal_year), "訂正削除履歴.csv")

  # An entry as the migration left the ones that were already in the books: a number, a baseline, no 入力日.
  def entry_from_before_the_history
    stamps = { created_at: 1.year.ago, updated_at: 1.year.ago }
    number = book.reload.next_entry_number
    book.update_columns(next_entry_number: number + 1)
    id = JournalEntry.insert_all!([ stamps.merge(fiscal_year_id: @year.id, date: Date.new(2026, 1, 5), description: "むかしの仕訳", number: number) ]).rows.first.first
    JournalEntryLine.insert_all!([ stamps.merge(journal_entry_id: id, account_id: account("101").id, side: 0, amount: 500),
                                   stamps.merge(journal_entry_id: id, account_id: account("102").id, side: 1, amount: 500) ])
    book.ledger_versions.create!(record_type: LedgerHistory::JOURNAL_ENTRY, record_number: number, version: 1, event: "baseline",
                                 content: LedgerHistory.send(:content_of, id))
    book.journal_entries.find(id)
  end

  # Three years with what carries over: opening balances (a bank balance and a 買掛金 nothing ever touches),
  # sales received the following year, expenses from the bank and from the owner's own money with a
  # private share, an asset depreciated over the years, and 消費税 accrued and paid.
  def three_years_of_books
    @year.destroy!
    years = [ 2025, 2026, 2027 ].map { |year| book.fiscal_years.create!(year: year, consumption_tax_method: :standard) }
    OpeningBalances.new(book).save(account("102").id.to_s => "500000", account("201").id.to_s => "30000") or flunk
    years.each do |fiscal_year|
      year = fiscal_year.year
      fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(year, 6, 30), received_on: Date.new(year, 7, 31))
      fiscal_year.revenues.create!(client_name: "年末の取引先", amount: 550_000, withholding_tax: 51_050, date: Date.new(year, 12, 20),
                                   received_on: (Date.new(year + 1, 1, 31) unless year == 2027))
      fiscal_year.expenses.create!(description: "家賃", amount: 120_000, category: :office, business_ratio: 40, date: Date.new(year, 3, 1))
      fiscal_year.expenses.create!(description: "書籍", amount: 3_300, category: :books, date: Date.new(year, 5, 5), payment_account: book.owner_account)
    end
    years.first.expenses.create!(description: "パソコン", amount: 400_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4,
                                 business_ratio: 80, date: Date.new(2025, 4, 10))
    years
  end
end
