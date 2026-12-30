# frozen_string_literal: true

require "test_helper"
require "support/zip_helper"
require "support/book_world"

# データのダウンロード: the page under a year, and the ZIP its button sends.
class ExportsTest < ActionDispatch::IntegrationTest
  include ZipHelper

  PDF = BookWorld::PDF

  setup do
    sign_in
    @bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567").account
    @year = book.fiscal_years.create!(year: 2026)
    @book_expense = @year.expenses.create!(description: "技術書", payee: "ほしぞら書房", amount: 3_520, category: :books, date: Date.new(2026, 5, 10),
                                           payment_account: @bank)
    @book_expense.receipts.attach(io: StringIO.new(PDF), filename: "r.pdf", content_type: "application/pdf")
    @year.expenses.create!(description: "電気代", amount: 12_000, category: :utilities, business_ratio: 50, date: Date.new(2026, 2, 3))
    @year.revenues.create!(client_name: "サンプル株式会社", amount: 550_000, date: Date.new(2026, 3, 31))
  end

  teardown { Rails.configuration.x.demo = false }

  test "the page says what the ZIP holds, with counts, and has one button that posts outside Turbo" do
    get fiscal_year_export_url(@year)

    assert_response :success
    assert_select "h1", text: "データのダウンロード"
    rows = css_select("#export-contents tr").map { |row| row.css("td").map { |cell| cell.text.strip } }
    assert_equal [ [ "経費.csv", "この年の経費（1件につき1行）", "2" ], [ "売上.csv", "この年の売上", "1" ],
                   [ "請求書・領収書.csv", "この年に発行した請求書・領収書（無効を含み、下書きは含みません）", "0" ],
                   [ "仕訳帳.csv", "この年の仕訳（1行ごとに伝票番号・入力日・支払先または取引先つき）", @year.journal_entries.count.to_s ],
                   [ "総勘定元帳.csv", "勘定科目ごとの元帳（前期繰越、相手方勘定科目、残高つき。数は勘定科目の数）", "9" ],
                   [ "訂正削除履歴.csv", "この年の仕訳の訂正と削除、使っている勘定科目の変更（変わった項目ごとに1行）", "0" ],
                   [ "経費/", "経費に添付したファイル", "1" ], [ "売上/", "売上に添付したファイル", "0" ],
                   [ "請求書・領収書/", "発行した請求書・領収書のPDF", "0" ] ], rows
    assert_select "form#export-download[method=post][action=?][data-turbo=false]", fiscal_year_export_path(@year) do
      assert_select "button[type=submit]", text: "ZIPをダウンロード"
    end
    assert_select "form[action=?]", fiscal_year_export_path(@year), count: 1
    assert_select "a[href=?]", fiscal_year_export_path(@year), count: 1 # the sidebar's link to this page, nothing that downloads
    assert_select "#export-no-files", count: 0
  end

  test "the notes: no 支払先, 要領収書 with a link to those expenses, and depreciation that has no row" do
    get fiscal_year_export_url(@year)

    assert_select "#export-notes li", count: 2
    assert_select "#export-notes li", text: "支払先が入っていない経費が1件あります。"
    assert_select "#export-notes li", text: /要領収書の経費が1件あります。/ do
      assert_select "a[href=?]", fiscal_year_expenses_path(@year, needs: "receipt"), text: "経費一覧で確認"
    end

    earlier = book.fiscal_years.create!(year: 2025)
    # 定額法 5年 from January: 480,000 × 0.200 = 96,000 in 2026 too
    earlier.expenses.create!(description: "カメラ", amount: 480_000, category: :equipment, kind: :asset, accounting_method: :normal_depreciation,
                             useful_life: 5, date: Date.new(2025, 1, 10), purchase_channel: :online, payee: "カメラのひかり堂")
    get fiscal_year_export_url(@year)
    assert_select "#export-notes li", count: 3
    assert_select "#export-notes li", text: /減価償却 ¥96,000 は経費\.csvにはなく、仕訳帳\.csvに入っています。/

    get fiscal_year_export_url(earlier) # every expense has a 支払先, none needs a receipt, nothing is carried over
    assert_select "#export-notes", count: 0
  end

  test "the sidebar links to the page from the year's own group" do
    get fiscal_year_url(@year)

    assert_select "nav a[href=?]", fiscal_year_export_path(@year), text: "データのダウンロード"
  end

  test "the button sends the ZIP as a private download" do
    post fiscal_year_export_url(@year)

    assert_response :success
    assert_equal "application/zip", response.media_type
    assert_match(/\Aattachment; filename="freemon-2026\.zip"/, response.headers["Content-Disposition"])
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal response.body.bytesize.to_s, response.headers["Content-Length"]

    entries = unzip(response.body)
    assert_equal YearExport::CSVS + [ "経費/2026-05-10_3520_ほしぞら書房_#{@book_expense.id}-1.pdf" ], entries.keys
    assert_equal PDF.b, entries.values.last
    assert_equal %w[電気代 技術書], csv_rows(entries, "経費.csv").map { |row| row["内容"] }
  end

  test "the ZIP's expense totals are the expense list's" do
    post fiscal_year_export_url(@year)
    rows = csv_rows(unzip(response.body), "経費.csv")

    get fiscal_year_expenses_url(@year)

    # 3,520 + 12,000 paid; 3,520 + 12,000 × 50% deducted
    assert_select "tfoot tr", text: /合計（支払額）\s*#{Regexp.escape(Freemon::Yen.format(rows.sum { |row| row["金額"].to_i }))}/
    assert_select "tfoot tr", text: /経費計上額（按分・償却後）\s*#{Regexp.escape(Freemon::Yen.format(rows.sum { |row| row["今年の経費計上額"].to_i }))}/
    assert_equal [ 15_520, 9_520 ], [ rows.sum { |row| row["金額"].to_i }, rows.sum { |row| row["今年の経費計上額"].to_i } ]
  end

  test "opening the address (as a prefetch would) only ever shows the page" do
    get fiscal_year_export_url(@year), headers: { "X-Sec-Purpose" => "prefetch", "Sec-Purpose" => "prefetch" }

    assert_equal "text/html", response.media_type
    assert_no_match(/zip/, response.headers["Content-Type"])
  end

  test "nothing is left in the temp folder after a download, or after one that fails" do
    before = temp_files

    post fiscal_year_export_url(@year)
    assert_response :success
    assert_equal before, temp_files

    blob = @book_expense.receipts.first.blob
    YearExport.class_eval do
      alias_method :copy_before_test, :copy
      define_method(:copy) { |*| raise IOError, "the disk went away" }
    end
    begin
      assert_raises(IOError) { post fiscal_year_export_url(@year) }
    ensure
      YearExport.class_eval do
        alias_method :copy, :copy_before_test
        remove_method :copy_before_test
        private :copy
      end
    end
    assert_equal before, temp_files
    assert blob.service.exist?(blob.key)
  end

  test "the download is rate limited, and the page is not" do
    Freemon::RateLimit.counting_in(ActiveSupport::Cache::MemoryStore.new) do
      5.times do
        post fiscal_year_export_url(@year)
        assert_response :success
      end
      post fiscal_year_export_url(@year)
      assert_response :too_many_requests

      get fiscal_year_export_url(@year)
      assert_response :success
    end
  end

  test "in the demo the page says only the lists are included, and the ZIP holds only them" do
    Rails.configuration.x.demo = true # the demo's one book is the database's first: this one

    get fiscal_year_export_url(@year)
    assert_select "#export-no-files", text: "デモではファイルを保存しないため、ZIPに入るのはCSVだけです。"
    assert_equal YearExport::CSVS, css_select("#export-contents tr td:first-child").map { |cell| cell.text.strip }

    post fiscal_year_export_url(@year)
    assert_response :success
    entries = unzip(response.body)
    assert_equal YearExport::CSVS, entries.keys
    assert_equal 2, csv_rows(entries, "経費.csv").size
    assert_empty listed_files(csv_rows(entries, "経費.csv"))
  end

  test "the demo's limit on writes doesn't count downloads, which have their own" do
    Rails.configuration.x.demo = true

    Freemon::RateLimit.counting_in(ActiveSupport::Cache::MemoryStore.new) do
      5.times { post fiscal_year_export_url(@year) }
      assert_response :success
      post fiscal_year_export_url(@year)
      assert_response :too_many_requests

      post fiscal_year_expenses_url(@year), params: { expense: { description: "x", amount: 1, date: "2026-01-01" } }
      assert_response :redirect # still allowed to write
    end
  end

  test "another person's year is a 404, page and download" do
    theirs = create_book.fiscal_years.create!(year: 2026)

    get fiscal_year_export_url(theirs)
    assert_response :not_found
    post fiscal_year_export_url(theirs)
    assert_response :not_found

    sign_out
    post fiscal_year_export_url(@year)
    assert_redirected_to new_session_url
  end

  test "nothing from another book is ever in the ZIP" do
    mine = BookWorld.new(self, marker: "自分")
    theirs = BookWorld.new(self, marker: "他人") # the same year, numbers and file names, with their own marker
    sign_in mine.user

    post fiscal_year_export_url(mine.fiscal_year)
    assert_response :success
    entries = unzip(response.body)

    assert_no_match(/他人/, entries.keys.join("\n"))
    entries.each { |name, bytes| assert_not_includes bytes.dup.force_encoding(Encoding::UTF_8).scrub, "他人", name }
    assert_match(/自分/, entries.fetch("経費.csv").force_encoding(Encoding::UTF_8))
    assert_equal [ mine.expense.id.to_s ], csv_rows(entries, "経費.csv").map { |row| row["ID"] }
    assert_equal [ mine.revenue.id.to_s ], csv_rows(entries, "売上.csv").map { |row| row["ID"] }
    assert_equal [ "INV-2099-001" ], csv_rows(entries, "請求書・領収書.csv").map { |row| row["番号"] }
    assert_equal mine.fiscal_year.journal_entries.pluck(:number).sort, csv_rows(entries, "仕訳帳.csv").map { |row| row["伝票番号"].to_i }.uniq.sort
    assert_equal 3, entries.keys.count { |name| name.include?("/") } # a receipt, an invoice, the issued 請求書
    assert_equal theirs.fingerprint, BookWorld.instance_method(:fingerprint).bind_call(theirs)
  end

  { "ja" => [ "データのダウンロード", "ZIPをダウンロード", "この年の売上" ],
    "en" => [ "Download data", "Download the ZIP", "This year's sales" ],
    "zh-CN" => [ "下载数据", "下载ZIP", "本年度的销售额" ] }.each do |locale, (title, button, sales)|
    test "the page in #{locale}, with the ZIP's own names left in Japanese" do
      user.update!(locale: locale)

      get fiscal_year_export_url(@year)

      assert_select "html[lang=?]", locale
      assert_select "h1", text: title
      assert_select "button[type=submit]", text: button
      assert_select "#export-contents td", text: sales
      assert_equal YearExport::CSVS + %w[経費/ 売上/ 請求書・領収書/],
                   css_select("#export-contents tr td:first-child").map { |cell| cell.text.strip }
      assert_select "nav a[href=?]", fiscal_year_export_path(@year), text: title
      assert_select "#export-notes li", count: 2
    end
  end

  private

  # This process's own (a temp file's name carries the pid): other test workers export at the same time.
  def temp_files = Dir.glob(File.join(Dir.tmpdir, "#{YearExport::TEMP_PREFIX}*-#{Process.pid}-*")).sort
end
