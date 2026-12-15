# frozen_string_literal: true

require "test_helper"

class RevenueImportTest < ActiveSupport::TestCase
  def import_csv(csv, **options) = RevenueImport.new(csv, book: book, **options)

  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2030)
    @tmpdir = Dir.mktmpdir
  end

  teardown do
    FileUtils.remove_entry(@tmpdir)
  end

  test "reads the usual ways of writing dates and amounts" do
    import = import_csv(<<~CSV)
      日付,取引先,金額
      2030-07-31,株式会社テックコープ,550000
      2030/8/31,株式会社テックコープ,"¥550,000"
      2030年9月15日,合同会社デザインラボ,２２０，０００円
    CSV

    assert_not import.errors?
    assert_equal [ [ 2, Date.new(2030, 7, 31), "株式会社テックコープ", 550_000 ],
                   [ 3, Date.new(2030, 8, 31), "株式会社テックコープ", 550_000 ],
                   [ 4, Date.new(2030, 9, 15), "合同会社デザインラボ", 220_000 ] ],
                 import.rows.map { |row| [ row.line, row[:date], row[:client_name], row[:amount] ] }
    assert import.rows.all? { |row| row.status == :new && row.fiscal_year == @fiscal_year }
  end

  test "accepts alternative headers and ignores extra columns" do
    english = import_csv("Date,Memo,Client,Amount\n2030-07-31,7月分,Acme,110000\n")
    japanese = import_csv("日付,取引先名,金額（税込）\n2030-07-31,Acme,110000\n")

    [ english, japanese ].each do |import|
      assert_not import.errors?
      assert_equal [ "Acme", 110_000 ], [ import.rows.first[:client_name], import.rows.first[:amount] ]
    end
  end

  test "reads Shift_JIS files, where Excel writes the yen sign as a backslash" do
    path = write_file("日付,取引先,金額\r\n2030/7/31,株式会社テックコープ,\"\\550,000\"\r\n".encode(Encoding::Windows_31J))
    import = RevenueImport.from_file(path, book: book)

    assert_not import.errors?
    assert_equal [ "株式会社テックコープ", 550_000 ], [ import.rows.first[:client_name], import.rows.first[:amount] ]
  end

  test "reads UTF-8 files with a byte order mark" do
    path = write_file("\uFEFF日付,取引先,金額\n2030-07-31,Acme,1000\n")
    assert_not RevenueImport.from_file(path, book: book).errors?
  end

  test "skips blank rows but reports file line numbers" do
    import = import_csv("日付,取引先,金額\n\n2030-07-31,Acme,1000\n,,\n2030-08-31,Acme,2000\n")
    assert_equal [ 3, 5 ], import.rows.map(&:line)
  end

  test "a missing column is reported and no rows are read" do
    import = import_csv("日付,金額\n2030-07-31,1000\n")

    assert import.errors?
    assert_match "取引先", import.problems.first
    assert_empty import.rows
  end

  test "a file without data rows is an error" do
    assert import_csv("日付,取引先,金額\n").errors?
  end

  test "row errors say what is wrong on which line" do
    import = import_csv(<<~CSV)
      日付,取引先,金額
      2030-02-30,Acme,1000
      2030-07-31,,1000
      2030-07-31,Acme,1000.5
      2030-07-31,Acme,-1000
      2029-12-31,Acme,1000
    CSV

    assert import.errors?
    assert import.rows.all? { |row| row.status == :error }
    messages = import.rows.to_h { |row| [ row.line, row.message ] }
    assert_match "日付が読めません", messages[2]
    assert_match "取引先が空です", messages[3]
    assert_match "金額が読めません", messages[4]
    assert_match "金額が読めません", messages[5]
    assert_match "2029年の年度がありません", messages[6]
  end

  test "rows matching an existing revenue are skipped, so re-running a file is safe" do
    csv = "日付,取引先,金額\n2030-07-31,Acme,1000\n2030-08-31,Acme,2000\n"
    assert_equal 2, import_csv(csv).save!

    rerun = import_csv(csv)
    assert_equal [ :duplicate, :duplicate ], rerun.rows.map(&:status)
    assert_equal 0, rerun.save!
    assert_equal 2, @fiscal_year.revenues.count
  end

  test "each row is saved to the fiscal year of its date" do
    next_year = book.fiscal_years.create!(year: 2031)
    import_csv("日付,取引先,金額\n2030-12-31,Acme,1000\n2031-01-05,Acme,2000\n").save!

    assert_equal [ 1000 ], @fiscal_year.revenues.pluck(:amount)
    assert_equal [ 2000 ], next_year.revenues.pluck(:amount)
  end

  test "nothing is saved while any row has an error" do
    import = import_csv("日付,取引先,金額\n2030-07-31,Acme,1000\n2030-07-31,,2000\n")

    assert_raises(RevenueImport::Invalid) { import.save! }
    assert_equal 0, Revenue.count
  end

  test "identical rows within the file are all kept, with a warning" do
    import = import_csv("日付,取引先,金額\n2030-07-31,Acme,1000\n2030-07-31,Acme,1000\n")

    assert_equal [ :new, :new ], import.rows.map(&:status)
    assert_match "2行目・3行目", import.warnings.first
  end


  test "reads an optional 源泉徴収 column; a blank cell or no column means none" do
    import = import_csv(<<~CSV)
      日付,取引先,金額,源泉徴収
      2030-07-31,株式会社テックコープ,1100000,"¥102,100"
      2030-08-31,合同会社デザインラボ,220000,
    CSV

    assert_not import.errors?
    assert_equal [ 102_100, 0 ], import.rows.map { |row| row[:withholding_tax] }
    assert_match "源泉徴収 ¥102,100", import.describe(import.rows.first)
    import.save!
    assert_equal [ 102_100, 0 ], @fiscal_year.revenues.order(:date).pluck(:withholding_tax)

    assert_equal [ 0 ], import_csv("日付,取引先,金額\n2030-09-30,Acme,110000\n").rows.map { |row| row[:withholding_tax] }
  end

  test "rejects 源泉徴収 that isn't a number or is more than the amount" do
    import = import_csv(<<~CSV)
      日付,取引先,金額,源泉徴収
      2030-07-31,Acme,110000,あり
      2030-08-31,Acme,110000,120000
    CSV

    assert import.errors?
    assert_match "源泉徴収が読めません", import.rows.first.message
    assert_match "源泉徴収税額は金額以下にしてください", import.rows.last.message
  end

  private

  def write_file(content)
    File.join(@tmpdir, "revenues.csv").tap { |path| File.binwrite(path, content) }
  end

  test "without an 入金日 column every row is received on its own date, into the default bank account" do
    bank = book.bank_accounts.create!(bank_name: "サンプル銀行", number: "1234567")
    import = import_csv("日付,取引先,金額\n2030-07-31,株式会社テックコープ,550000\n")

    import.save!

    sale = @fiscal_year.revenues.sole
    assert_equal [ Date.new(2030, 7, 31), bank.account ], [ sale.received_on, sale.deposit_account ]
    assert_equal 2, sale.journal_entries.count # the sale and its collection
    assert_no_match(/入金/, import.describe(import.rows.first))
  end

  test "with an 入金日 column, a date is when it was paid and a blank cell is a sale not paid yet" do
    import = import_csv(<<~CSV)
      日付,取引先,金額,入金日
      2030-07-31,株式会社テックコープ,550000,2030/8/31
      2030-08-31,株式会社テックコープ,550000,
      2030-09-30,株式会社テックコープ,550000,2030-09-30
    CSV

    assert_not import.errors?
    assert_equal [ Date.new(2030, 8, 31), nil, Date.new(2030, 9, 30) ], import.rows.map { |row| row[:received_on] }
    assert_match "(入金 2030-08-31)", import.describe(import.rows.first)
    assert_match "(未入金)", import.describe(import.rows.second)

    import.save!
    assert_equal [ "2030-08-31" ], @fiscal_year.revenues.unreceived.map { |sale| sale.date.iso8601 }
    assert_nil @fiscal_year.revenues.first.deposit_account # no bank account in this book: the plain 普通預金
  end

  test "rejects an 入金日 that can't be read or is before the sale" do
    import = import_csv(<<~CSV)
      日付,取引先,金額,入金日
      2030-07-31,株式会社テックコープ,550000,来月
      2030-08-31,株式会社テックコープ,550000,2030-08-01
    CSV

    assert import.errors?
    assert_equal [ 'この行: 入金日が読めません: "来月"', "この行: 入金日は売上の日付以降にしてください" ], import.rows.map { |row| "この行: #{row.message}" }
  end

  test "a row already there is a duplicate whatever its 入金日" do
    @fiscal_year.revenues.create!(client_name: "株式会社テックコープ", amount: 550_000, date: Date.new(2030, 7, 31))

    import = import_csv("日付,取引先,金額,入金日\n2030-07-31,株式会社テックコープ,550000,2030-08-31\n")

    assert_equal [ :duplicate ], import.rows.map(&:status)
  end
end
