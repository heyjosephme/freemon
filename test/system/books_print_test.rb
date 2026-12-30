# frozen_string_literal: true

require "application_system_test_case"

# The books on paper, as Chrome prints them: the browser itself makes the PDF
# (the app generates none) and the test reads it. What is for the screen is
# gone, the heading says whose books these are, the table's heading rows are
# on every sheet, no entry is split across sheets, and in the whole
# 総勘定元帳 each account starts a new one.
class BooksPrintTest < ApplicationSystemTestCase
  ENTRIES = 90

  setup do
    book.create_business_profile!(trade_name: "サンプル制作室", name: "山田 太郎")
    @fiscal_year = book.fiscal_years.create!(year: 2028)
    # Each expense is a three-line entry (雑費, 事業主貸 / 普通預金) with amounts of its own: 80% and 20% of a number no other has.
    ENTRIES.times do |index|
      @fiscal_year.expenses.create!(description: "PRINT#{format("%03d", index)}", amount: 100_000 + index * 10, business_ratio: 80,
                                    date: Date.new(2028, 1, 1) + index.days)
    end
    sign_in
  end

  test "the 仕訳帳: heading, repeated table headings, no navigation, and no entry split across sheets" do
    visit fiscal_year_journal_entries_path(@fiscal_year, date_from: "2028-01-01")
    assert_selector "button", text: "印刷" # shown by JavaScript
    sheets = printed

    assert_operator sheets.size, :>, 2
    first = sheets.first
    assert_includes first, "サンプル制作室 山田 太郎"
    assert_includes first, "印刷日 #{Date.current.iso8601}"
    assert_includes first, "条件: 日付 2028-01-01〜"
    assert_includes first, "2028年 仕訳帳"
    assert_not_includes first, "帳簿:", "one book: its name isn't needed beside the 屋号"
    sheets.each_with_index do |sheet, index|
      assert_includes sheet, "伝票番号", "sheet #{index + 1} has the table's heading"
      assert_includes sheet, "借方科目", "sheet #{index + 1} has the table's heading"
      %w[ホーム 手動仕訳 条件をクリア 検索 ログアウト].each { |word| assert_not_includes sheet, word, "sheet #{index + 1}" }
    end
    assert_not_includes sheets.join, "印刷\n" # the button itself

    # An entry's two debit amounts are on the same sheet as its description, for every entry.
    ENTRIES.times do |index|
      amount = 100_000 + index * 10
      parts = [ "PRINT#{format("%03d", index)}", yen(amount * 80 / 100), yen(amount - amount * 80 / 100), yen(amount) ]
      holding = parts.map { |part| sheets.index { |sheet| sheet.include?(part) } }
      assert_equal 1, holding.uniq.size, "entry #{index} is split: #{parts.zip(holding).inspect}"
    end
  end

  test "the whole 総勘定元帳: every account that has entries, each on a new sheet, with its headings" do
    create_book(user: user, name: "もうひとつの帳簿") # several books: the printed page names this one

    visit general_ledger_fiscal_year_path(@fiscal_year)
    click_on "全科目を表示（印刷用）"
    assert_selector "section.ledger-account", count: 3
    sheets = printed

    assert_includes sheets.first, "サンプル制作室 山田 太郎"
    assert_includes sheets.first, "帳簿: #{book.name}"
    starts = [ "102 普通預金", "190 事業主貸", "510 雑費" ].map { |heading| sheets.index { |sheet| sheet.include?(heading) } }
    assert_equal starts.sort, starts
    assert_equal 3, starts.uniq.size, "each account starts a sheet of its own"
    starts.each { |index| assert_equal 1, [ "102 普通預金 (資産)", "190 事業主貸 (資産)", "510 雑費 (費用)" ].count { |heading| sheets[index].include?(heading) } }
    sheets.each_with_index do |sheet, index|
      assert_includes sheet, "相手方勘定科目", "sheet #{index + 1} has the table's heading"
      assert_not_includes sheet, "ホーム"
    end
    assert_equal 3, sheets.count { |sheet| sheet.include?("期末残高") }, "an account's 期末残高 is printed once, at its end"
  end

  test "the books print on A4 landscape, body text about 9pt and nothing under 7.5pt, with long account names and eight-digit amounts inside the sheet" do
    bank = book.bank_accounts.create!(label: "とても長い名前の事業用メイン口座（決済専用）", bank_name: "サンプル銀行", number: "1234567")
    @fiscal_year.expenses.create!(description: "LONGNAME 長い摘要の経費で、何を買ったのかを省略せずに書いたもの", payee: "とても長い名前の支払先株式会社 東京本店",
                                  amount: 12_345_678, business_ratio: 80, date: Date.new(2028, 12, 1), payment_account: bank.account)

    [ fiscal_year_journal_entries_path(@fiscal_year), general_ledger_fiscal_year_path(@fiscal_year, account_id: bank.account.id),
      whole_ledger_fiscal_year_path(@fiscal_year) ].each do |path|
      visit path
      assert_selector "h1"
      sheets = printed_as_the_page_asks

      sheets.each do |sheet|
        assert_in_delta 841.9, sheet.width, 1.0, "#{path}: A4 on its side"
        assert_in_delta 595.3, sheet.height, 1.0, path
      end
      runs = sheets.flat_map { |sheet| sheet.runs.map { |run| [ sheet, run ] } }
      sizes = runs.map { |_sheet, run| run.font_size.round(1) }
      assert_operator sizes.min, :>=, 7.5, "#{path}: the smallest text printed is #{sizes.min}pt"
      assert_in_delta 9.0, sizes.tally.max_by(&:last).first, 0.2, "#{path}: most of the text, the table's cells"
      runs.each { |sheet, run| assert_operator run.endx, :<=, sheet.width - 20, "#{path}: #{run.text} runs off the sheet" }

      text = sheets.map { |sheet| sheet.text.gsub(/[[:blank:]]+/, " ") }.join("\n")
      # A long name wraps inside its column: both its ends are on the sheet. An amount is never broken.
      expected = [ "¥12,345,678", "とても長い名前の", "（決済専用）" ]
      expected += [ "¥9,876,542", "190 事業主貸" ] unless path.include?("account_id") # the 雑費 share (80%), and a short name left whole
      expected.each { |part| assert_includes text, part, path }
    end
  end

  test "another page prints as the browser would: upright, at its own size" do
    visit fiscal_year_expenses_path(@fiscal_year)
    assert_selector "h1"

    sheet = printed_pages.first
    assert_operator sheet.height, :>, sheet.width
  end

  private

  def yen(amount) = Freemon::Yen.format(amount)

  def printed_pages = PDF::Reader.new(StringIO.new(Base64.decode64(page.driver.browser.print_page))).pages

  # The same, on the paper the page's own CSS asks for, as the print dialog does when it is left alone
  # (WebDriver's print keeps its own sheet whatever the page says, and only turns it).
  def printed_as_the_page_asks
    pdf = page.driver.browser.execute_cdp("Page.printToPDF", preferCSSPageSize: true).fetch("data")
    PDF::Reader.new(StringIO.new(Base64.decode64(pdf))).pages
  end

  # The text of each sheet Chrome prints of the page, spaces evened out.
  def printed = printed_pages.map { |sheet| sheet.text.gsub(/[[:blank:]]+/, " ") }
end
