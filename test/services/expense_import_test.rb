# frozen_string_literal: true

require "test_helper"

# Reading files, line numbers, dates, amounts and saving are shared with
# RevenueImport (see CsvImport) and tested there.
class ExpenseImportTest < ActiveSupport::TestCase
  def import_csv(csv, **options) = ExpenseImport.new(csv, book: book, **options)

  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2030)
  end

  test "reads every column" do
    import = import_csv(<<~CSV)
      日付,内容,金額,カテゴリ,按分率,インボイス,購入方法
      2030-07-01,MacBook Pro,"¥298,000",備品,８０％,○,オンライン
    CSV

    assert_not import.errors?
    assert_equal({ date: Date.new(2030, 7, 1), description: "MacBook Pro", amount: 298_000, category: "equipment",
                   business_ratio: 80, invoice_eligible: true, purchase_channel: "online", payee: nil,
                   payment_account: nil, # no bank account, and the book doesn't manage cash: the plain 普通預金
                   kind: "ordinary", accounting_method: nil, useful_life: nil },
                 import.rows.first.attributes)
  end

  test "支払先 is an optional column: trimmed, empty for a blank cell, and a file without it reads as before" do
    import = import_csv(<<~CSV)
      日付,内容,支払先,金額
      2030-07-01,技術書,　ほしぞら書房 ,3520
      2030-07-02,文房具,,880
    CSV

    assert_not import.errors?
    assert_equal [ "ほしぞら書房", nil ], import.rows.map { |row| row[:payee] }
    assert_match "支払先: ほしぞら書房", import.describe(import.rows.first)
    assert_no_match "支払先", import.describe(import.rows.last)
    import.save!
    assert_equal [ "ほしぞら書房", nil ], @fiscal_year.expenses.order(:date).pluck(:payee)

    without = import_csv("日付,内容,金額\n2030-08-01,切手,840\n")
    assert_not without.errors?
    without.save!
    assert_nil @fiscal_year.expenses.find_by!(description: "切手").payee

    assert_predicate import_csv("日付,内容,金額,支払先\n2030-09-01,長い,100,#{"あ" * 101}\n"), :errors?
  end

  test "in a book that manages cash and has no bank account, 支払元 is 現金" do
    book.update!(cash_managed: true)

    assert_equal book.cash_account, import_csv("日付,内容,金額\n2030-07-01,文房具,3300\n").rows.first[:payment_account]
  end

  test "支払元 is the book's default bank account, as on the form" do
    bank = book.bank_accounts.create!(bank_name: "サンプル銀行", number: "1234567")
    import = import_csv("日付,内容,金額\n2030-07-01,文房具,3300\n")

    import.save!

    expense = @fiscal_year.expenses.sole
    assert_equal bank.account, expense.payment_account
    assert_equal "普通預金（サンプル銀行）", expense.journal_entries.sole.credit_lines.sole.account.name
  end

  test "区分, 償却方法 and 耐用年数 make an asset; a blank 償却方法 is picked from the amount" do
    import = import_csv(<<~CSV)
      日付,内容,金額,区分,償却方法,耐用年数
      2030-07-15,MacBook Pro,500000,資産,定額,４年
      2030-07-20,モニター,150000,資産,,
      2030-08-01,ディスプレイアーム,150000,,一括,
    CSV

    assert_not import.errors?, import.rows.map(&:message).inspect
    assert_equal [ [ "asset", "normal_depreciation", 4 ], [ "asset", "small_asset_special", nil ], [ "asset", "lump_sum_3_year", nil ] ],
                 import.rows.map { |row| row.attributes.values_at(:kind, :accounting_method, :useful_life) }
  end

  test "asset rules come back as plain Japanese messages" do
    import = import_csv("日付,内容,金額,区分,償却方法\n2030-07-15,サーバー,600000,資産,定額\n")
    assert_equal "耐用年数を2〜50年で入力してください（例: パソコン 4年）", import.rows.first.message
  end

  test "購入方法 takes オンライン or 店頭, and defaults to 店頭・対面" do
    { "オンライン" => "online", "ｵﾝﾗｲﾝ" => "online", "online" => "online", "o" => "online",
      "店頭" => "in_person", "対面" => "in_person", "" => "in_person" }.each do |cell, expected|
      import = import_csv("日付,内容,金額,購入方法\n2030-08-15,X,1000,#{cell}\n")
      assert_equal expected, import.rows.first[:purchase_channel], cell
    end
    assert_equal "in_person", import_csv("日付,内容,金額\n2030-08-15,X,1000\n").rows.first[:purchase_channel]
    assert import_csv("日付,内容,金額,購入方法\n2030-08-15,X,1000,郵送\n").errors?
  end

  test "blank optional cells mean その他 and 100%, and leave インボイス unset" do
    import = import_csv("日付,内容,金額,カテゴリ,按分率,インボイス\n2030-08-15,技術書,3520,,,\n")
    assert_equal [ "other", 100, nil ], import.rows.first.attributes.values_at(:category, :business_ratio, :invoice_eligible)
  end

  test "without an インボイス column the status is left unset" do
    import = import_csv("日付,内容,金額\n2030-08-15,技術書,3520\n")
    assert_nil import.rows.first[:invoice_eligible]
  end

  test "a category can be named by its key, its form label, or any part of the label" do
    { "equipment" => "equipment", "備品・器具 (Equipment)" => "equipment", "器具" => "equipment",
      "ｿﾌﾄｳｪｱ" => "software", "Books" => "books", "通信費" => "communication" }.each do |name, key|
      import = import_csv("日付,内容,金額,カテゴリ\n2030-08-15,X,1000,#{name}\n")
      assert_equal key, import.rows.first[:category], name
    end
  end

  test "家賃 and 水道光熱費 answer to everyday names too, and コワーキング still works" do
    { "家賃" => "office", "事務所" => "office", "コワーキング" => "office", "地代家賃" => "office", "Rent" => "office",
      "水道光熱費" => "utilities", "光熱費" => "utilities", "utilities" => "utilities",
      "接待交際費" => "entertainment", "交際費" => "entertainment", "接待" => "entertainment" }.each do |name, key|
      import = import_csv("日付,内容,金額,カテゴリ\n2030-08-15,X,1000,#{name}\n")
      assert_equal key, import.rows.first[:category], name
    end
  end

  test "an unknown category lists the valid ones" do
    row = import_csv("日付,内容,金額,カテゴリ\n2030-08-15,ランチ,1000,食費\n").rows.first

    assert_equal :error, row.status
    assert_match "カテゴリが不明です", row.message
    assert_match "備品・器具", row.message
  end

  test "按分率 must be a whole percentage from 1 to 100" do
    rows = import_csv("日付,内容,金額,按分率\n#{%w[0 120 0.8 半分].map { |ratio| "2030-08-15,X,1000,#{ratio}\n" }.join}").rows
    assert rows.all? { |row| row.status == :error && row.message.include?("按分率は1〜100") }
  end

  test "インボイス takes y or n, and null or blank for unset" do
    { "y" => true, "Y" => true, "ｙ" => true, "n" => false, "N" => false, "ｎ" => false,
      "○" => true, "yes" => true, "あり" => true, "×" => false, "no" => false }.each do |cell, expected|
      assert_equal expected, invoice_status(cell), cell
    end
    [ "null", "未設定", "-" ].each { |cell| assert_nil invoice_status(cell), cell }
    assert import_csv("日付,内容,金額,インボイス\n2030-08-15,X,1000,たぶん\n").errors?
  end

  test "saving creates the expense, and re-running the file skips it" do
    csv = "日付,内容,金額,カテゴリ,按分率\n2030-07-01,MacBook Pro,298000,備品,80\n"
    assert_equal 1, import_csv(csv).save!

    expense = @fiscal_year.expenses.sole
    assert_equal [ "equipment", 80, 238_400, nil ],
                 [ expense.category, expense.business_ratio, expense.deductible_amount, expense.invoice_eligible ]
    assert_equal [ :duplicate ], import_csv(csv).rows.map(&:status)
  end

  test "内容 is required, the optional columns are not" do
    import = import_csv("日付,金額\n2030-07-01,1000\n")

    assert_match "内容", import.problems.first
    assert_no_match "カテゴリ", import.problems.first
  end

  private

  def invoice_status(cell)
    import = import_csv("日付,内容,金額,インボイス\n2030-08-15,X,1000,#{cell}\n")
    assert_not import.errors?, cell
    import.rows.first[:invoice_eligible]
  end
end
