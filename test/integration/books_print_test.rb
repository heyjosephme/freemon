# frozen_string_literal: true

require "test_helper"

# What the books carry for paper, checked in the markup and the stylesheet
# (BooksPrintTest, a system test, prints them in a browser): the heading that
# only paper shows, the 印刷 button that only JavaScript shows, the classes
# that hide the screen's furniture, and the page with the whole 総勘定元帳.
class BooksPrintMarkupTest < ActionDispatch::IntegrationTest
  setup do
    sign_in
    @first = book.fiscal_years.create!(year: 2027)
    @fiscal_year = book.fiscal_years.create!(year: 2028)
    OpeningBalances.new(book).save(account("102").id.to_s => "500000", account("201").id.to_s => "30000") or flunk
    @fiscal_year.expenses.create!(description: "机", amount: 10_000, business_ratio: 80, date: Date.new(2028, 1, 5))
  end

  test "the printed heading names the book, until 事業者情報 has a 屋号 or a 氏名, and the book as well for someone with several" do
    get fiscal_year_journal_entries_url(@fiscal_year)
    assert_select "#print-heading.hidden.print\\:block p", text: book.name
    assert_select "#print-heading p", text: "印刷日 #{Date.current.iso8601}"
    assert_select "#print-heading p", text: /帳簿:|条件:/, count: 0

    book.create_business_profile!(trade_name: "サンプル制作室", name: "山田 太郎")
    get fiscal_year_journal_entries_url(@fiscal_year)
    assert_select "#print-heading p", text: "サンプル制作室 山田 太郎"
    assert_select "#print-heading p", text: /帳簿:/, count: 0

    book.business_profile.update!(trade_name: nil)
    create_book(user: user, name: "もうひとつの帳簿")
    get general_ledger_fiscal_year_url(@fiscal_year, account_id: account("102").id)
    assert_select "#print-heading p", text: "山田 太郎"
    assert_select "#print-heading p", text: "帳簿: #{book.name}"
  end

  test "the printed heading says what the list was searched by" do
    get fiscal_year_journal_entries_url(@fiscal_year), params: { date_from: "2028-01-01", date_to: "2028-03-31", amount_min: "1000", q: "机", entry_number: "3" }

    assert_select "#print-heading p", text: "条件: 日付 2028-01-01〜2028-03-31、金額 ¥1,000〜、「机」、伝票番号 3"
  end

  test "what is for the screen is marked to stay off paper, in both books" do
    [ fiscal_year_journal_entries_url(@fiscal_year), general_ledger_fiscal_year_url(@fiscal_year, account_id: account("102").id),
      whole_ledger_fiscal_year_url(@fiscal_year) ].each do |page|
      get page
      assert_select "nav.print\\:hidden"                                  # the sidebar
      assert_select "button[hidden][data-controller=print][data-action='print#print'].print\\:hidden", text: "印刷"
      assert_select "main a.print\\:hidden", text: "← 戻る"
      assert_select "form#journal-search:not(.print\\:hidden)", count: 0
      assert_select "thead", minimum: 1                                   # heading rows repeat on each sheet by themselves
      assert_select "tfoot:not(.table-row-group)", count: 0, message: "a footer group would be printed on every sheet"
    end

    get fiscal_year_journal_entries_url(@fiscal_year)
    assert_select "tbody.break-inside-avoid", count: @fiscal_year.journal_entries.count # one body per entry
    assert_select "tbody.break-inside-avoid tr", minimum: 2                             # an entry of several lines is one body
  end

  test "the stylesheet has the print rules the pages ask for" do
    css = Rails.root.join("app/assets/builds/tailwind.css").read

    assert_match(/@media print\{[^@]*\.print\\:hidden\{display:none\}/, css)
    assert_match(/@media print\{[^@]*\.print\\:block\{display:block\}/, css)
    assert_match(/@media print\{[^@]*\.print\\:break-before-page\{break-before:page\}/, css)
    assert_match(/\.break-inside-avoid\{break-inside:avoid\}/, css)
    assert_match(/@page\{margin:12mm\}/, css)
    assert_no_match(/@media print\{html\{font-size/, css, "no page's print is shrunk from the stylesheet")
  end

  test "only the two books ask for a landscape sheet and their own print size" do
    [ fiscal_year_journal_entries_url(@fiscal_year), general_ledger_fiscal_year_url(@fiscal_year, account_id: account("102").id),
      whole_ledger_fiscal_year_url(@fiscal_year) ].each do |page|
      get page
      assert_select "style#books-print[media=print]", text: /@page \{ size: A4 landscape; margin: 10mm; \}\s+html \{ font-size: 13\.7px; \}/
    end

    [ fiscal_year_url(@fiscal_year), balance_sheet_fiscal_year_url(@fiscal_year), fiscal_year_expenses_url(@fiscal_year), accounts_url ].each do |page|
      get page
      assert_select "style#books-print", count: 0
    end
  end

  test "the whole 総勘定元帳 has every account with an entry or a balance brought forward, each after a page break, closing where the sheet does" do
    get general_ledger_fiscal_year_url(@fiscal_year)
    assert_select "a[href=?]", whole_ledger_fiscal_year_path(@fiscal_year), text: "全科目を表示（印刷用）"

    get whole_ledger_fiscal_year_url(@fiscal_year)
    sections = css_select("section.ledger-account")
    # 普通預金 and 事業主貸 and 雑費 have the desk; 買掛金 and 元入金 only what 2027 left them.
    assert_equal [ "102 普通預金 (資産)", "190 事業主貸 (資産)", "201 買掛金 (負債)", "300 元入金 (資本)", "510 雑費 (費用)" ], sections.map { |section| section.at_css("h2").text }
    assert_equal [ false, true, true, true, true ], sections.map { |section| section["class"].include?("print:break-before-page") }

    report = BalanceSheetReport.new(@fiscal_year)
    closing = sections.to_h { |section| [ section.at_css("h2").text[/\A\S+/], section.css(".closing-balance td").last.text.strip ] }
    assert_equal({ "102" => yen(490_000), "190" => yen(2_000), "201" => yen(30_000), "300" => yen(470_000), "510" => yen(8_000) }, closing)
    assert_equal yen(report.closing_balance(account("102"))), closing["102"]
    assert_equal yen(report.opening_capital), closing["300"]
    assert_equal 3, css_select(".brought-forward").size # 普通預金, 買掛金, 元入金
    assert_select "form#journal-search", count: 0
  end

  test "a year without entries or balances has nothing to print, and another person's year is a 404" do
    empty = create_book(user: user)
    theirs = create_book.fiscal_years.create!(year: 2028)

    get whole_ledger_fiscal_year_url(theirs)
    assert_response :not_found

    get whole_ledger_fiscal_year_url(@first) # the first year: the 開始仕訳, nothing brought forward
    assert_select "section.ledger-account", count: 3
    assert_select ".brought-forward", count: 0
    assert empty
  end

  private

  def account(code) = book.accounts.find_by!(code: code)

  def yen(amount) = Freemon::Yen.format(amount)
end
