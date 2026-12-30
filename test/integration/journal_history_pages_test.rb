# frozen_string_literal: true

require "test_helper"

# What the books show of their history: the 伝票番号 and 入力日 of every entry
# in the 仕訳帳 and the 総勘定元帳, an entry's and an account's versions, and
# the entries that were deleted. All of it is read-only.
class JournalHistoryPagesTest < ActionDispatch::IntegrationTest
  setup do
    sign_in
    @fiscal_year = book.fiscal_years.create!(year: Date.current.year)
  end

  # --- 仕訳帳 and 総勘定元帳

  test "an entry has the same number in both books, linked to its history, with its 入力日 as a full date" do
    expense = create_expense(amount: 10_000, business_ratio: 80)
    entry = expense.journal_entries.sole
    today = Time.current.to_date.iso8601

    get fiscal_year_journal_entries_url(@fiscal_year)
    assert_select "h1", text: "#{@fiscal_year.year}年 仕訳帳"
    assert_select "th", text: "伝票番号"
    assert_select "tr#entry-#{entry.number} a[href=?]", journal_history_path(entry.number), text: entry.number.to_s
    assert_select "tr#entry-#{entry.number} td", text: /入力日 #{today}/
    assert_select "tr#entry-#{entry.number} td", text: expense.date.iso8601

    %w[510 190 102].each do |code|
      get general_ledger_fiscal_year_url(@fiscal_year, account_id: account(code).id)
      assert_select "th", text: "伝票番号"
      assert_select "tbody a[href=?]", journal_history_path(entry.number), text: entry.number.to_s
      assert_select "tbody td", text: /入力日 #{today}/
      assert_select "tbody td", text: expense.date.iso8601
    end
  end

  test "the other 仕訳帳 address leads to this one" do
    get journal_fiscal_year_url(@fiscal_year)

    assert_response :moved_permanently
    assert_redirected_to fiscal_year_journal_entries_url(@fiscal_year)
  end

  test "相手方勘定科目 is the other side's account, or 諸口 when there are several" do
    create_expense(amount: 10_000, business_ratio: 80) # 雑費 8,000 + 事業主貸 2,000 / 普通預金 10,000

    get general_ledger_fiscal_year_url(@fiscal_year, account_id: account("102").id)
    assert_select "th", text: "相手方勘定科目"
    assert_select "tbody td", text: "諸口"

    get general_ledger_fiscal_year_url(@fiscal_year, account_id: account("510").id)
    assert_select "tbody td", text: "102 普通預金"
    assert_select "tbody td", text: "諸口", count: 0
  end

  test "訂正あり marks an entry corrected since it was recorded, 後日入力 one entered over two months after its date; neither marks the rest" do
    plain = create_expense(description: "そのまま").journal_entries.sole
    corrected = create_expense(description: "直した")
    corrected.update!(amount: 12_000)
    old_year = book.fiscal_years.create!(year: @fiscal_year.year - 1)
    late = old_year.expenses.create!(description: "去年の分", amount: 5_000, date: Date.new(old_year.year, 6, 1)).journal_entries.sole
    in_december = old_year.expenses.create!(description: "年末の分", amount: 5_000, date: Date.current - 59.days) if (Date.current - 59.days).year == old_year.year

    get fiscal_year_journal_entries_url(@fiscal_year)
    assert_select "tr#entry-#{corrected.journal_entries.sole.number} td", text: /訂正あり/
    assert_select "tr#entry-#{plain.number} td", text: /訂正あり|後日入力/, count: 0

    get fiscal_year_journal_entries_url(old_year)
    assert_select "tr#entry-#{late.number} td", text: /後日入力/
    assert_select "tr#entry-#{late.number} td", text: /入力日 #{Date.current.iso8601}/, message: "the year it was entered in is part of the date"
    assert_select "tr#entry-#{in_december.journal_entries.sole.number} td", text: /後日入力/, count: 0 if in_december

    get general_ledger_fiscal_year_url(@fiscal_year, account_id: account("510").id)
    assert_select "tbody td", text: /訂正あり/, count: 1
  end

  test "an entry from before the history shows 記録開始前, never a date" do
    entry = entry_from_before_the_history

    get fiscal_year_journal_entries_url(@fiscal_year)
    assert_select "tr#entry-#{entry.number} td", text: /記録開始前/
    assert_select "tr#entry-#{entry.number} td", text: /入力日/, count: 0

    get general_ledger_fiscal_year_url(@fiscal_year, account_id: account("101").id)
    assert_select "tbody td", text: /記録開始前/

    get journal_history_url(entry.number)
    assert_select "dd", text: "記録開始前"
    assert_select "li", text: /記録開始/
    assert_select "li span.ml-auto", text: "" # nobody: it was there before anyone was recorded
  end

  # --- 前期繰越: the ledger closes where the 貸借対照表 does

  test "in the second and third year every account's closing balance is the 貸借対照表's" do
    first, second, third = three_years_of_books

    [ second, third ].each do |fiscal_year|
      report = BalanceSheetReport.new(fiscal_year)
      get balance_sheet_fiscal_year_url(fiscal_year)
      sheet = text_of(css_select("main").to_s)
      assert_includes sheet, "資産 = 負債 + 資本 ✓"

      book.accounts.ordered.each do |ledger_account|
        get general_ledger_fiscal_year_url(fiscal_year, account_id: ledger_account.id)
        closing = css_select(".closing-balance td").last&.text&.strip

        if ledger_account.asset? || ledger_account.liability?
          expected = report.closing_balance(ledger_account)
          assert_equal yen(expected), closing || yen(0), "#{fiscal_year.year} #{ledger_account.code}"
          assert_includes sheet, "#{ledger_account.display_name} #{yen(expected)}", "#{fiscal_year.year} #{ledger_account.code} on the sheet" unless expected.zero?
        elsif ledger_account.code == "300"
          assert_equal yen(report.opening_capital), closing, "#{fiscal_year.year} 元入金"
          assert_includes sheet, "元入金（期首） #{yen(report.opening_capital)}"
        end
      end
    end

    # The first year opens with nothing brought forward; the second brings the first's bank balance.
    get general_ledger_fiscal_year_url(first, account_id: account("102").id)
    assert_select ".brought-forward", count: 0
    get general_ledger_fiscal_year_url(second, account_id: account("102").id)
    assert_select ".brought-forward td", text: "前期繰越"
    assert_select ".brought-forward td", text: "#{second.year}-01-01"
    assert_select ".brought-forward td", text: yen(BalanceSheetReport.new(first).closing_balance(account("102")))
    # 事業主貸 and 事業主借 start every year at nothing, as on the sheet.
    %w[190 290].each do |code|
      get general_ledger_fiscal_year_url(third, account_id: account(code).id)
      assert_select ".brought-forward", count: 0
    end
  end

  test "an account that only carries a balance over still shows 前期繰越 and 期末残高; one with nothing shows the empty message" do
    first, second, = three_years_of_books

    # 買掛金 opened with a balance and nothing ever touched it.
    payable = account("201")
    get general_ledger_fiscal_year_url(second, account_id: payable.id)
    assert_select ".brought-forward td", text: "前期繰越"
    assert_select ".brought-forward td", text: yen(30_000)
    assert_select ".closing-balance td", text: yen(30_000)
    assert_select "p", text: "この勘定科目の取引はありません。", count: 0
    assert_select "tbody tr", count: 1

    # In the book's first year it had its opening entry, and nothing was brought forward.
    get general_ledger_fiscal_year_url(first, account_id: payable.id)
    assert_select ".brought-forward", count: 0
    assert_select ".closing-balance td", text: yen(30_000)

    # 現金 was never used.
    get general_ledger_fiscal_year_url(second, account_id: account("101").id)
    assert_select "p", text: "この勘定科目の取引はありません。"
    assert_select ".closing-balance", count: 0
  end

  # --- an entry's history

  test "a correction shows what changed, before and after: an amount, a date, the 摘要" do
    expense = create_expense(description: "設備", amount: 10_000, date: Date.current - 3.days)
    patch fiscal_year_expense_url(@fiscal_year, expense), params: { expense: { description: "机", amount: 12_000, date: (Date.current - 2.days).iso8601 } }
    entry = expense.journal_entries.sole

    get journal_history_url(entry.number)

    assert_select "h1", text: "伝票番号 #{entry.number} の履歴"
    assert_select "a[href=?]", fiscal_year_journal_entries_path(@fiscal_year, anchor: "entry-#{entry.number}"), text: "#{@fiscal_year.year}年の仕訳帳でこの仕訳を見る"
    newest, oldest = css_select("ol > li").map { |item| text_of(item.to_s) }
    assert_match(/\A\d{4}-\d\d-\d\d \d\d:\d\d 訂正 経費の変更/, newest)
    assert_includes newest, "日付 #{(Date.current - 3.days).iso8601} → #{(Date.current - 2.days).iso8601}"
    assert_includes newest, "摘要 経費: 設備 → 経費: 机"
    assert_includes newest, "借方 510 雑費 ¥10,000 → ¥12,000"
    assert_includes newest, "貸方 102 普通預金 ¥10,000 → ¥12,000"
    assert_match(/作成 経費の登録/, oldest)
    assert_includes oldest, "借方 510 雑費 ¥10,000"
    assert_not_includes oldest, "→"
    assert_select "ol a[href=?]", edit_fiscal_year_expense_path(@fiscal_year, expense), text: "経費の変更"
  end

  test "按分 from 100% to 80%: the expense line changes and the 事業主貸 line is shown as added, not as a change" do
    expense = create_expense(amount: 10_000, business_ratio: 100)
    expense.update!(business_ratio: 80)

    get journal_history_url(expense.journal_entries.sole.number)

    newest = text_of(css_select("ol > li").first.to_s)
    assert_includes newest, "借方 510 雑費 ¥10,000 → ¥8,000"
    assert_includes newest, "借方 190 事業主貸 ¥2,000 追加"
    assert_not_includes newest, "普通預金", "the line that didn't move is left out"

    expense.update!(business_ratio: 100)
    get journal_history_url(expense.journal_entries.sole.number)
    assert_includes text_of(css_select("ol > li").first.to_s), "借方 190 事業主貸 ¥2,000 削除"
  end

  test "a changed account is one line removed and one added" do
    expense = create_expense(amount: 10_000, category: :other)
    expense.update!(category: :communication)

    get journal_history_url(expense.journal_entries.sole.number)

    newest = text_of(css_select("ol > li").first.to_s)
    assert_includes newest, "借方 503 通信費 ¥10,000 追加"
    assert_includes newest, "借方 510 雑費 ¥10,000 削除"
  end

  test "account names are shown as they were when each version was recorded" do
    expense = create_expense(amount: 10_000)
    account("510").update!(name: "その他の経費")
    expense.update!(amount: 12_000)

    get journal_history_url(expense.journal_entries.sole.number)

    newest, oldest = css_select("ol > li").map { |item| text_of(item.to_s) }
    assert_includes newest, "510 その他の経費 ¥10,000 → ¥12,000"
    assert_includes oldest, "510 雑費 ¥10,000"
  end

  test "who is the display name, 利用者 without one, and empty when nobody was signed in; never the address" do
    user.update!(display_name: "山田")
    post fiscal_year_expenses_url(@fiscal_year), params: { expense: { description: "設備", amount: 10_000, date: Date.current.iso8601, category: "other" } }
    expense = @fiscal_year.expenses.sole
    expense.update!(amount: 11_000) # outside a request: nobody
    entry = expense.journal_entries.sole

    get journal_history_url(entry.number)
    assert_equal [ "", "山田" ], css_select("ol > li span.ml-auto").map { |who| who.text.strip }

    user.update!(display_name: nil)
    get journal_history_url(entry.number)
    assert_equal [ "", "利用者" ], css_select("ol > li span.ml-auto").map { |who| who.text.strip }
    assert_not_includes response.body, user.email_address
  end

  test "a deleted expense's entry still has its history, without the links that lead nowhere" do
    expense = create_expense(description: "消した経費", amount: 10_000)
    entry = expense.journal_entries.sole
    path = edit_fiscal_year_expense_path(@fiscal_year, expense)
    expense.destroy!

    get journal_history_url(entry.number)

    assert_response :success
    assert_select "dd", text: "削除されています"
    assert_select "dd", text: "経費: 消した経費"
    newest = text_of(css_select("ol > li").first.to_s)
    assert_match(/削除 経費の削除/, newest)
    assert_includes newest, "借方 510 雑費 ¥10,000"
    assert_select "a[href=?]", path, count: 0
    assert_select "a[href*=?]", "#entry-#{entry.number}", count: 0
    assert_select "a[href=?]", deleted_journal_entries_path(year: @fiscal_year.year)
  end

  test "a long history shows its latest twenty versions, and the rest on request" do
    expense = create_expense(amount: 10_000)
    25.times { |time| expense.update!(amount: 10_001 + time) }
    number = expense.journal_entries.sole.number

    get journal_history_url(number)
    assert_select "ol > li", count: 20
    assert_includes text_of(css_select("ol > li").first.to_s), "¥10,024 → ¥10,025"
    assert_select "a[href=?]", journal_history_path(number, all: 1), text: "以前の6件を表示"

    get journal_history_url(number, all: 1)
    assert_select "ol > li", count: 26
    assert_match(/作成/, text_of(css_select("ol > li").last.to_s))
    assert_select "a", text: /件を表示/, count: 0
  end

  test "a cause nothing knows is shown neutrally, and a cause that is gone is plain text" do
    expense = create_expense(amount: 10_000)
    entry = expense.journal_entries.sole
    first = book.ledger_versions.of(LedgerHistory::JOURNAL_ENTRY, entry.number).sole
    book.ledger_versions.create!(first.attributes.slice("record_type", "record_number", "content", "source_type", "source_id", "role")
                                      .merge(version: 2, event: "corrected", trigger_type: "SomethingNew", trigger_id: 1, trigger_event: "reticulated"))
    book.ledger_versions.create!(first.attributes.slice("record_type", "record_number", "content", "source_type", "source_id", "role")
                                      .merge(version: 3, event: "corrected", trigger_type: "Expense", trigger_id: 0, trigger_event: "exploded"))

    get journal_history_url(entry.number)

    assert_response :success
    assert_equal 2, css_select("ol > li").count { |item| text_of(item.to_s).include?("訂正 その他の操作") }
  end

  test "the book is named on the history page only when the user has more than one" do
    number = create_expense.journal_entries.sole.number

    get journal_history_url(number)
    assert_select "dt", text: "帳簿", count: 0

    create_book(user: user, name: "もうひとつの帳簿")
    get journal_history_url(number)
    assert_select "dt", text: "帳簿"
    assert_select "dd", text: book.name
  end

  test "a number is this book's: one it doesn't have is a 404, and one both have shows this book's entry" do
    mine = create_expense(description: "自分の経費").journal_entries.sole
    theirs = create_book.fiscal_years.create!(year: @fiscal_year.year)
    2.times { theirs.expenses.create!(description: "他人の経費", amount: 9_999, date: Date.current) }
    assert_equal [ 1, 2 ], theirs.journal_entries.order(:number).pluck(:number)

    get journal_history_url(2)
    assert_response :not_found

    get journal_history_url(mine.number)
    assert_select "dd", text: "経費: 自分の経費"
    assert_no_match(/他人/, response.body)

    get "/journal/abc/history"
    assert_response :not_found
  end

  # --- 削除された仕訳

  test "deleted entries are listed by the year they were in, linked from the 仕訳帳, each leading to its history" do
    kept = create_expense(description: "残す")
    gone = create_expense(description: "消す")
    number = gone.journal_entries.sole.number
    gone.destroy!

    get fiscal_year_journal_entries_url(@fiscal_year)
    assert_select "a[href=?]", deleted_journal_entries_path(year: @fiscal_year.year), text: "削除された仕訳 (1)"

    get deleted_journal_entries_url(year: @fiscal_year.year)
    assert_select "h1", text: "削除された仕訳"
    assert_select "option[selected]", text: "#{@fiscal_year.year}年"
    assert_select "tbody tr", count: 1
    assert_select "tbody a[href=?]", journal_history_path(number), text: number.to_s
    assert_select "tbody td", text: "経費: 消す"
    assert_select "tbody td", text: "経費の削除"
    assert_no_match(/残す/, response.body)
    assert kept

    get fiscal_year_journal_entries_url(book.fiscal_years.create!(year: @fiscal_year.year + 1))
    assert_select "a", text: /削除された仕訳/, count: 0
  end

  test "the deleted entries of a year that was itself deleted are still there, under that year" do
    following = book.fiscal_years.create!(year: @fiscal_year.year + 1)
    create_expense(amount: 500_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4)
    number = following.journal_entries.sole.number # the following year's depreciation, and nothing else
    following.destroy!

    get deleted_journal_entries_url
    assert_select "option", text: "#{following.year}年"
    assert_select "option", count: 1, message: "the years come from the history: this year has no deleted entry"

    get deleted_journal_entries_url(year: following.year)
    assert_select "tbody a[href=?]", journal_history_path(number)
    assert_select "tbody td", text: "年度の削除"
    assert_select "tbody td", text: "#{following.year}-12-31"

    get journal_history_url(number)
    assert_select "dd", text: "削除されています"
    assert_select "a[href=?]", deleted_journal_entries_path(year: following.year)
  end

  test "with nothing deleted the page says so" do
    get deleted_journal_entries_url

    assert_select "p", text: "削除された仕訳はありません。"
    assert_select "table", count: 0
  end

  # --- 勘定科目

  test "an account's own history: its code, name and type, change by change, and why" do
    added = book.accounts.create!(code: "520", name: "研修費", account_type: :expense)
    patch account_url(added), params: { account: { code: "520", name: "研修・セミナー費", name_en: "Training", account_type: "expense" } }
    patch account_url(added), params: { account: { code: "520", name: "研修・セミナー費", name_en: "Training courses", account_type: "expense" } }
    patch account_url(added), params: { account: { code: "521", name: "研修・セミナー費", name_en: "Training courses", account_type: "asset" } }

    get accounts_url
    assert_select "a[href=?]", history_account_path(added), text: "履歴"

    get history_account_url(added)
    assert_select "h1", text: "521 研修・セミナー費 の履歴"
    retyped, renamed, created = css_select("ol > li").map { |item| text_of(item.to_s) }
    assert_equal 3, css_select("ol > li").size, "the English name alone is no version"
    assert_includes retyped, "コード 520 → 521"
    assert_includes retyped, "区分 費用 → 資産"
    assert_not_includes retyped, "科目名"
    assert_includes renamed, "訂正 手入力"
    assert_includes renamed, "科目名 研修費 → 研修・セミナー費"
    assert_includes created, "コード 520"
    assert_includes created, "区分 費用"
  end

  test "an account made with the book or with a bank account says so" do
    bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567")
    bank.update!(label: "メイン")

    get history_account_url(bank.account)
    renamed, created = css_select("ol > li").map { |item| text_of(item.to_s) }
    assert_includes renamed, "訂正 口座の変更"
    assert_includes renamed, "科目名 普通預金（事業用） → 普通預金（メイン）"
    assert_includes created, "作成 口座の登録"
    assert_select "ol a[href=?]", business_profile_path, text: "口座の変更"

    get history_account_url(account("510"))
    assert_includes text_of(css_select("ol > li").sole.to_s), "作成 帳簿の作成"

    get history_account_url(create_book.accounts.first)
    assert_response :not_found
  end

  # --- nothing here changes anything

  test "the history pages offer nothing to press but links" do
    expense = create_expense
    expense.update!(amount: 12_000)
    gone = create_expense
    gone.destroy!

    [ journal_history_url(expense.journal_entries.sole.number), deleted_journal_entries_url, history_account_url(account("510")) ].each do |page|
      assert_no_difference -> { LedgerVersion.count } do
        get page
      end
      assert_select "main form[method=post]", count: 0
      assert_select "main input[name=_method]", count: 0
    end
  end

  # --- other languages

  test "in English and Chinese the new terms are the glossary's, followed by the original" do
    expense = create_expense(amount: 10_000, business_ratio: 80)
    expense.update!(amount: 12_000)
    number = expense.journal_entries.sole.number

    user.update!(locale: "en")
    get general_ledger_fiscal_year_url(@fiscal_year, account_id: account("102").id)
    assert_select "th", text: "Entry number (伝票番号)"
    assert_select "th", text: "Contra account (相手方勘定科目)"
    assert_select "td", text: "Sundries (諸口)"
    assert_select "td", text: /Date entered \(入力日\) \d{4}-\d\d-\d\d/
    assert_select "td", text: /Corrected/
    get journal_history_url(number)
    assert_select "h1", text: "History of entry number (伝票番号) #{number}"
    assert_includes text_of(css_select("ol > li").first.to_s), "Corrected Expense changed"

    user.update!(locale: "zh-CN")
    get general_ledger_fiscal_year_url(@fiscal_year, account_id: account("102").id)
    assert_select "th", text: "传票编号（伝票番号）"
    assert_select "th", text: "对方科目（相手方勘定科目）"
    assert_select "td", text: "诸口（諸口）"
    get journal_history_url(number)
    assert_includes text_of(css_select("ol > li").first.to_s), "订正 修改经费"
  end

  # --- queries

  test "the books and the deleted list take the same number of queries for many entries as for few" do
    pages = -> { [ fiscal_year_journal_entries_url(@fiscal_year), general_ledger_fiscal_year_url(@fiscal_year, account_id: account("102").id),
                   deleted_journal_entries_url(year: @fiscal_year.year) ] }
    fill = lambda do |count|
      count.times { |time| create_expense(description: "経費#{time}", amount: 1_000 + time).tap { |expense| expense.update!(amount: 2_000 + time) } }
      (count / 2).times { create_expense.destroy! }
    end

    fill.(4)
    few = pages.call.map { |page| queries { get page } }
    fill.(40)
    many = pages.call.map { |page| queries { get page } }

    assert_equal few, many
    assert_select "tbody tr", count: 22 # the deleted list: 2 + 20
  end

  private

  def create_expense(**attributes)
    @fiscal_year.expenses.create!({ description: "設備", amount: 10_000, category: :other, date: Date.current }.merge(attributes))
  end

  def account(code) = book.accounts.find_by!(code: code)

  def yen(amount) = Freemon::Yen.format(amount)

  # The text of a piece of a page, its parts a space apart.
  def text_of(html) = Nokogiri::HTML5.fragment(html).xpath(".//text()").map { |node| node.text.gsub(/[[:space:]]+/, " ").strip }.reject(&:empty?).join(" ")

  def queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end

  # An entry as the migration left the ones that were already in the books: a number, a baseline, no 入力日.
  def entry_from_before_the_history
    stamps = { created_at: 1.year.ago, updated_at: 1.year.ago }
    number = book.reload.next_entry_number
    book.update_columns(next_entry_number: number + 1)
    id = JournalEntry.insert_all!([ stamps.merge(fiscal_year_id: @fiscal_year.id, date: Date.new(@fiscal_year.year, 1, 5), description: "むかしの仕訳", number: number) ]).rows.first.first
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
    @fiscal_year.destroy!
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
