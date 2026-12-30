# frozen_string_literal: true

require "test_helper"
require "support/zip_helper"

class YearExportTest < ActiveSupport::TestCase
  include ZipHelper

  PDF = "%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n"
  # Every byte value, so a copy that touched the encoding or the line ends would show.
  PHOTO = (0..255).to_a.pack("C*") * 40

  setup do
    @bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567").account
    book.create_business_profile!(trade_name: "テスト事務所", name: "テスト 太郎")
    @client = book.clients.create!(name: "サンプル株式会社")
    @year = book.fiscal_years.create!(year: 2026)

    @book_expense = @year.expenses.create!(description: "技術書", payee: "ほしぞら書房", amount: 3_520, category: :books, date: Date.new(2026, 5, 10),
                                           payment_account: @bank, invoice_eligible: true)
    attach(@book_expense.receipts, PDF, "レシート.PDF", "application/pdf")
    attach(@book_expense.receipts, PHOTO, "IMG_0001.jpg", "image/jpeg")
    # 家事按分 50%, no 支払先, no 支払元, in person with no receipt.
    @power = @year.expenses.create!(description: "電気代", amount: 12_000, category: :utilities, business_ratio: 50, date: Date.new(2026, 2, 3))
    # 定額法 4年 from July: 500,000 × 0.250 × 6/12 = 62,500
    @pc = @year.expenses.create!(description: "PC", payee: "青葉電機", amount: 500_000, category: :equipment, kind: :asset, purchase_channel: :online,
                                 accounting_method: :normal_depreciation, useful_life: 4, date: Date.new(2026, 7, 15), payment_account: @bank,
                                 invoice_eligible: false)

    @sale = @year.revenues.create!(client_name: "サンプル株式会社", amount: 550_000, withholding_tax: 51_050, date: Date.new(2026, 3, 31),
                                   received_on: Date.new(2026, 4, 30), deposit_account: @bank)
    attach(@sale.invoices, PDF, "invoice.pdf", "application/pdf")
    @unpaid = @year.revenues.create!(client_name: "みどり商店", amount: 110_000, date: Date.new(2026, 6, 30))

    @invoice = document(Date.new(2026, 4, 30)).tap(&:issue!)                       # INV-2026-001: 50,000 + 10% = 55,000
    @voided = document(Date.new(2026, 5, 31)).tap(&:issue!).tap(&:void!)           # INV-2026-002
    @draft = document(Date.new(2026, 6, 30))                                       # INV-2026-003, never issued
  end

  test "the ZIP holds the six lists and a folder of files for each kind of record" do
    entries = export

    assert_equal %w[経費.csv 売上.csv 請求書・領収書.csv 仕訳帳.csv 総勘定元帳.csv 訂正削除履歴.csv], entries.keys.first(6)
    assert_equal [ "経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-1.pdf",
                   "経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-2.jpg",
                   "売上/2026-03-31_550000_サンプル株式会社_#{@sale.id}-1.pdf",
                   "請求書・領収書/2026-04-30_55000_サンプル株式会社_請求書_INV-2026-001.pdf",
                   "請求書・領収書/2026-05-31_55000_サンプル株式会社_請求書_INV-2026-002.pdf" ], entries.keys.drop(6)
  end

  test "経費.csv has one row per expense, in the import's words, with its files in one cell" do
    rows = csv_rows(export, "経費.csv")

    assert_equal YearExport::EXPENSE_HEADERS, rows.first.keys
    assert_equal 3, rows.size, "one row per expense, though one has two files"
    assert_equal({ "ID" => @power.id.to_s, "日付" => "2026-02-03", "支払先" => nil, "内容" => "電気代", "金額" => "12000", "カテゴリ" => "水道光熱費",
                   "按分率" => "50", "今年の経費計上額" => "6000", "支払元" => "普通預金", "インボイス" => nil, "購入方法" => "店頭・対面",
                   "区分" => "経費", "償却方法" => nil, "耐用年数" => nil, "ファイル" => nil }, rows[0])
    assert_equal({ "ID" => @book_expense.id.to_s, "日付" => "2026-05-10", "支払先" => "ほしぞら書房", "内容" => "技術書", "金額" => "3520",
                   "カテゴリ" => "書籍・学習", "按分率" => "100", "今年の経費計上額" => "3520", "支払元" => @bank.name, "インボイス" => "あり",
                   "購入方法" => "店頭・対面", "区分" => "経費", "償却方法" => nil, "耐用年数" => nil,
                   "ファイル" => "経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-1.pdf\n経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-2.jpg" },
                 rows[1])
    assert_equal [ "PC", "500000", "62500", "なし", "オンライン", "資産", "定額法", "4" ],
                 rows[2].values_at("内容", "金額", "今年の経費計上額", "インボイス", "購入方法", "区分", "償却方法", "耐用年数")
  end

  test "what 経費.csv says, the CSV import reads back as the same expenses" do
    other = create_book
    other.fiscal_years.create!(year: 2026)
    import = ExpenseImport.new(export.fetch("経費.csv").force_encoding(Encoding::UTF_8).delete_prefix("\uFEFF"), book: other)

    assert_not import.errors?, import.rows.map(&:message).compact.inspect
    columns = %i[date payee description amount category business_ratio invoice_eligible purchase_channel kind accounting_method useful_life]
    assert_equal @year.expenses.order(:date, :id).map { |expense| columns.map { |column| expense.public_send(column) } },
                 import.rows.map { |row| columns.map { |column| row[column] } }
  end

  test "売上.csv, 請求書・領収書.csv and 仕訳帳.csv" do
    entries = export
    registered = @invoice.register_revenue! # 55,000 on the issue date, unreceived, with a copy of the PDF

    entries = export
    sales = csv_rows(entries, "売上.csv")
    assert_equal YearExport::REVENUE_HEADERS, sales.first.keys
    assert_equal [ { "ID" => @sale.id.to_s, "日付" => "2026-03-31", "取引先" => "サンプル株式会社", "金額" => "550000", "源泉徴収" => "51050",
                     "入金日" => "2026-04-30", "入金先" => @bank.name, "請求書番号" => nil,
                     "ファイル" => "売上/2026-03-31_550000_サンプル株式会社_#{@sale.id}-1.pdf" },
                   { "ID" => registered.id.to_s, "日付" => "2026-04-30", "取引先" => "サンプル株式会社", "金額" => "55000", "源泉徴収" => "0",
                     "入金日" => nil, "入金先" => nil, "請求書番号" => "INV-2026-001",
                     "ファイル" => "売上/2026-04-30_55000_サンプル株式会社_#{registered.id}-1.pdf" },
                   { "ID" => @unpaid.id.to_s, "日付" => "2026-06-30", "取引先" => "みどり商店", "金額" => "110000", "源泉徴収" => "0",
                     "入金日" => nil, "入金先" => nil, "請求書番号" => nil, "ファイル" => nil } ], sales

    documents = csv_rows(entries, "請求書・領収書.csv")
    assert_equal YearExport::DOCUMENT_HEADERS, documents.first.keys
    assert_equal [ { "種類" => "請求書", "番号" => "INV-2026-001", "発行日" => "2026-04-30", "取引日" => nil, "取引先" => "サンプル株式会社",
                     "金額" => "55000", "源泉徴収" => "0", "状態" => "発行済み",
                     "ファイル" => "請求書・領収書/2026-04-30_55000_サンプル株式会社_請求書_INV-2026-001.pdf" },
                   { "種類" => "請求書", "番号" => "INV-2026-002", "発行日" => "2026-05-31", "取引日" => nil, "取引先" => "サンプル株式会社",
                     "金額" => "55000", "源泉徴収" => "0", "状態" => "無効",
                     "ファイル" => "請求書・領収書/2026-05-31_55000_サンプル株式会社_請求書_INV-2026-002.pdf" } ], documents

    journal = csv_rows(entries, "仕訳帳.csv")
    assert_equal YearExport::JOURNAL_HEADERS, journal.first.keys
    assert_equal @year.journal_entries.sum { |entry| entry.lines.size }, journal.size, "one row per line"
    assert_equal journal.map { |row| row["日付"] }.sort, journal.map { |row| row["日付"] }, "in order"
    journal.group_by { |row| row["伝票番号"] }.each do |id, lines|
      assert_equal lines.sum { |line| line["借方金額"].to_i }, lines.sum { |line| line["貸方金額"].to_i }, "entry #{id} balances"
      assert_equal 1, lines.map { |line| line.values_at("日付", "摘要") }.uniq.size
    end
    assert(journal.all? { |row| row["借方科目"].present? ^ row["貸方科目"].present? })
    power = journal.select { |row| row["伝票番号"] == @power.journal_entries.sole.number.to_s }
    assert_equal [ [ "水道光熱費", "6000", nil, nil ], [ "事業主貸", "6000", nil, nil ], [ nil, nil, "普通預金", "12000" ] ],
                 power.map { |row| row.values_at("借方科目", "借方金額", "貸方科目", "貸方金額") }
  end

  test "every path in a ファイル column is in the ZIP, and every file in the ZIP is listed once" do
    @invoice.register_revenue!
    entries = export

    listed = %w[経費.csv 売上.csv 請求書・領収書.csv].flat_map { |name| listed_files(csv_rows(entries, name)) }
    assert_equal entries.keys.reject { |name| name.end_with?(".csv") }.sort, listed.sort
    assert_equal listed.uniq, listed
    assert_equal 6, listed.size
  end

  test "files are in the ZIP byte for byte, and stored without compressing them again" do
    io = YearExport.new(@year).to_io
    bytes = io.read
    io.close
    entries = unzip(bytes)

    assert_equal PDF.b, entries.fetch("経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-1.pdf")
    assert_equal PHOTO.b, entries.fetch("経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-2.jpg")
    assert_equal @invoice.pdf.download, entries.fetch("請求書・領収書/2026-04-30_55000_サンプル株式会社_請求書_INV-2026-001.pdf")

    Zip::File.open_buffer(StringIO.new(bytes)) do |zip|
      zip.each do |entry|
        assert_equal Zip::Entry::EFS, entry.gp_flags & Zip::Entry::EFS, "#{entry.name} isn't flagged UTF-8"
        assert_equal entry.name.end_with?(".csv") ? Zip::Entry::DEFLATED : Zip::Entry::STORED, entry.compression_method
      end
    end
  end

  test "user text never makes a path, a refused name or a long one" do
    names = { "../../etc/passwd" => "etcpasswd", "..\\..\\evil" => "evil", "a/b\\c:d*e?f\"g<h>i|j" => "abcdefghij",
              " . 先頭と末尾 . " => "先頭と末尾", "改\n行\tタブ\u202Eと制御" => "改 行 タブと制御", "あ" * 100 => "あ" * 40,
              "…" => "…", "   " => nil, "/" => nil }
    expenses = names.keys.map.with_index(1) do |payee, day|
      @year.expenses.create!(description: "x", payee: payee, amount: 100 + day, date: Date.new(2026, 9, day)).tap do |expense|
        attach(expense.receipts, PDF, "../../#{payee}.pdf", "application/pdf")
      end
    end
    strange = @year.expenses.create!(description: "x", amount: 999, date: Date.new(2026, 9, 30))
    attach(strange.receipts, PDF, "no-extension", "application/pdf")
    attach(strange.receipts, PDF, "bad.e x/t", "application/pdf")
    attach(strange.receipts, PDF, "archive.tar.GZ", "application/gzip")

    entries = export

    expenses.zip(names.values).each_with_index do |(expense, name), index|
      expected = [ "2026-09-#{format("%02d", index + 1)}", expense.amount, name, "#{expense.id}-1" ].compact.join("_")
      assert_includes entries.keys, "経費/#{expected}.pdf"
    end
    assert_includes entries.keys, "経費/2026-09-30_999_#{strange.id}-1"
    assert_includes entries.keys, "経費/2026-09-30_999_#{strange.id}-2"
    assert_includes entries.keys, "経費/2026-09-30_999_#{strange.id}-3.gz"

    entries.each_key do |path|
      folder, name, *rest = path.split("/")
      assert_empty rest, path
      next if name.nil? # a list, at the top

      assert_includes [ "経費", "売上", "請求書・領収書" ], folder
      assert_no_match(/[\\:*?"<>|\p{Cc}\p{Cf}]|\A[. ]|[. ]\z|\.\./, name)
      assert_operator name.bytesize, :<=, 200
    end
  end

  test "names that would be one file on Windows or macOS are told apart" do
    twin = lambda do |number|
      document(Date.new(2026, 8, 31), number: number).tap(&:issue!)
    end
    twin.("INV-A")
    twin.("inv-a")                       # differs in case only
    twin.("INV-é")                       # é as one character
    twin.("INV-e\u0301")                 # é as e + accent
    receipt = document(Date.new(2026, 8, 31), number: "INV-A", kind: :receipt).tap(&:issue!) # the same number, another kind

    entries = export
    names = entries.keys.grep(/2026-08-31/)

    assert_equal 5, names.size
    assert_equal 5, names.map { |name| name.unicode_normalize(:nfkc).downcase }.uniq.size, names.inspect
    assert_includes names, "請求書・領収書/2026-08-31_55000_サンプル株式会社_請求書_INV-A.pdf"
    assert_includes names, "請求書・領収書/2026-08-31_55000_サンプル株式会社_請求書_inv-a-2.pdf"
    assert_includes names, "請求書・領収書/2026-08-31_55000_サンプル株式会社_領収書_INV-A.pdf"
    assert_equal 1, names.count { |name| name.end_with?("INV-é-2.pdf") }
    assert_equal names.sort, listed_files(csv_rows(entries, "請求書・領収書.csv")).grep(/2026-08-31/).sort
    assert_equal receipt.pdf.download, entries.fetch("請求書・領収書/2026-08-31_55000_サンプル株式会社_領収書_INV-A.pdf")
  end

  test "a cell Excel would run as a formula is made harmless, and numbers stay numbers" do
    [ "=1+1", "+81-3-0000", "-5", "@SUM(A1)", "\t=1", "\r=1" ].each_with_index do |text, index|
      @year.expenses.create!(description: text, payee: text, amount: 100, date: Date.new(2026, 10, index + 1)) # 支払先 is trimmed, 内容 isn't
    end
    @year.revenues.create!(client_name: "=HYPERLINK(\"http://example.com\")", amount: 1_000, date: Date.new(2026, 10, 1))

    entries = export
    cells = csv_rows(entries, "経費.csv").select { |row| row["日付"].start_with?("2026-10") }.flat_map { |row| row.values_at("支払先", "内容") }

    assert_equal [ "'=1+1", "'+81-3-0000", "'-5", "'@SUM(A1)", "'=1", "'=1" ], cells.each_slice(2).map(&:first)
    assert_equal [ "'=1+1", "'+81-3-0000", "'-5", "'@SUM(A1)", "'\t=1", "'\r=1" ], cells.each_slice(2).map(&:last)
    assert(cells.compact.none? { |cell| cell.match?(/\A[=+\-@\t\r]/) }, cells.inspect)
    assert_equal "'=HYPERLINK(\"http://example.com\")", csv_rows(entries, "売上.csv").find { |row| row["日付"] == "2026-10-01" }["取引先"]
    assert(csv_rows(entries, "経費.csv").all? { |row| row["金額"].match?(/\A\d+\z/) && row["日付"].match?(/\A\d{4}-\d\d-\d\d\z/) })
    assert_no_match(/'=|'\+|'-|'@/, entries.fetch("仕訳帳.csv").force_encoding(Encoding::UTF_8).lines.first)
  end

  test "drafts and other years are left out, and void documents are in" do
    later = book.fiscal_years.create!(year: 2027)
    later.expenses.create!(description: "来年の経費", amount: 1_000, date: Date.new(2027, 1, 5))
    later.revenues.create!(client_name: "来年の売上先", amount: 1_000, date: Date.new(2027, 1, 5))
    document(Date.new(2027, 1, 31), subject: "来年の請求").tap(&:issue!)

    entries = export
    everything = entries.select { |name, _| name.end_with?(".csv") }.values.join.force_encoding(Encoding::UTF_8)

    assert_no_match(/来年|2027|INV-2026-003/, everything)
    assert_no_match(/2027|INV-2026-003/, entries.keys.join("\n"))
    assert_equal %w[発行済み 無効], csv_rows(entries, "請求書・領収書.csv").map { |row| row["状態"] }

    assert_equal %w[INV-2027-001], csv_rows(export(later), "請求書・領収書.csv").map { |row| row["番号"] }
  end

  test "an empty year is four lists of headers" do
    empty = create_book.fiscal_years.create!(year: 2026)

    entries = export(empty)

    assert_equal YearExport::CSVS, entries.keys
    assert_equal "\uFEFF#{YearExport::EXPENSE_HEADERS.join(",")}\r\n", entries.fetch("経費.csv").force_encoding(Encoding::UTF_8)
    assert_empty csv_rows(entries, "仕訳帳.csv")
    assert_equal [ 0, 0, 0, 0, 0 ], YearExport.new(empty).summary.then { |s| [ s.expenses, s.revenues, s.documents, s.journal_entries, s.files ] }
  end

  test "the amounts add up: paid as the list's total, deducted as the list's less what earlier years' assets depreciate" do
    earlier = book.fiscal_years.create!(year: 2025)
    # 定額法 5年 from January: 480,000 × 0.200 = 96,000 a year, and so in 2026
    earlier.expenses.create!(description: "カメラ", amount: 480_000, category: :equipment, kind: :asset, accounting_method: :normal_depreciation,
                             useful_life: 5, date: Date.new(2025, 1, 10))

    rows = csv_rows(export, "経費.csv")
    summary = YearExport.new(@year).summary

    assert_equal 515_520, rows.sum { |row| row["金額"].to_i }                # 3,520 + 12,000 + 500,000: the list's 合計（支払額）
    assert_equal @year.expenses.sum(:amount), rows.sum { |row| row["金額"].to_i }
    assert_equal 72_020, rows.sum { |row| row["今年の経費計上額"].to_i }     # 3,520 + 6,000 + 62,500
    assert_equal 96_000, summary.carried_depreciation
    assert_equal @year.total_expenses, rows.sum { |row| row["今年の経費計上額"].to_i } + summary.carried_depreciation

    journal = csv_rows(export, "仕訳帳.csv")
    assert_equal journal.sum { |row| row["借方金額"].to_i }, journal.sum { |row| row["貸方金額"].to_i }
    assert_operator journal.sum { |row| row["借方金額"].to_i }, :>, 0
    assert_equal 96_000, journal.select { |row| row["摘要"].include?("カメラ") && row["借方科目"] == "減価償却費" }.sum { |row| row["借方金額"].to_i }
  end

  test "the summary counts what the ZIP will hold, and what is worth a look first" do
    summary = YearExport.new(@year).summary

    assert_equal [ 3, 2, 2, @year.journal_entries.count ], [ summary.expenses, summary.revenues, summary.documents, summary.journal_entries ]
    assert_equal [ 2, 1, 2, 5 ], [ summary.expense_files, summary.revenue_files, summary.document_files, summary.files ]
    assert_equal 1, summary.without_payee     # 電気代
    assert_equal 1, summary.receipts_missing  # 電気代: in person, nothing attached
    assert_equal 0, summary.carried_depreciation
  end

  test "a file the disk has lost is named as missing in its row, and the rest still comes" do
    lost = @book_expense.receipts.first.blob
    lost.service.delete(lost.key)
    gone = @invoice.pdf.blob
    gone.service.delete(gone.key)

    entries = export

    assert_equal "（ファイルが見つかりません）\n経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-2.jpg",
                 csv_rows(entries, "経費.csv").find { |row| row["内容"] == "技術書" }["ファイル"]
    assert_equal [ "（ファイルが見つかりません）", "請求書・領収書/2026-05-31_55000_サンプル株式会社_請求書_INV-2026-002.pdf" ],
                 csv_rows(entries, "請求書・領収書.csv").map { |row| row["ファイル"] }
    assert_equal PHOTO.b, entries.fetch("経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-2.jpg")
    assert_equal 3, entries.keys.count { |name| name.include?("/") }
  end

  test "without files (the demo) it is the lists alone, with nothing in their ファイル columns" do
    export = YearExport.new(@year, files: false)
    io = export.to_io
    entries = unzip(io.read)
    io.close

    assert_equal YearExport::CSVS, entries.keys
    assert_empty %w[経費.csv 売上.csv 請求書・領収書.csv].flat_map { |name| listed_files(csv_rows(entries, name)) }
    assert_equal 3, csv_rows(entries, "経費.csv").size
    assert_equal 0, export.summary.files
  end

  test "the temp file is gone from the disk as soon as the ZIP is built, and after a failure too" do
    before = temp_files

    io = YearExport.new(@year).to_io
    assert_not File.exist?(io.path), "the open file has no name left on disk"
    assert_equal before, temp_files
    assert_operator io.size, :>, PHOTO.bytesize
    io.close

    broken = YearExport.new(@year)
    broken.define_singleton_method(:csv) { |_rows| raise IOError, "disk full" }
    assert_raises(IOError) { broken.to_io }
    assert_equal before, temp_files
  end

  test "the lists are Japanese whatever language is being read" do
    japanese = export
    english = I18n.with_locale(:en) { export }

    assert_equal japanese.keys, english.keys
    YearExport::CSVS.each { |name| assert_equal japanese.fetch(name), english.fetch(name), name }
  end

  private

  def export(fiscal_year = @year)
    io = YearExport.new(fiscal_year).to_io
    unzip(io.read)
  ensure
    io&.close
  end

  def attach(attachments, bytes, filename, content_type)
    attachments.attach(io: StringIO.new(bytes), filename: filename, content_type: content_type)
  end

  def document(issued_on, **attributes)
    book.documents.new(client: @client, issued_on: issued_on, subject: "作業", **attributes).tap do |document|
      document.lines.build(description: "作業", quantity: 10, unit_price: 5_000)
      document.save!
    end
  end

  # This process's own (a temp file's name carries the pid): other test workers export at the same time.
  def temp_files = Dir.glob(File.join(Dir.tmpdir, "#{YearExport::TEMP_PREFIX}*-#{Process.pid}-*")).sort
end
