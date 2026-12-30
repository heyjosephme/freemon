# frozen_string_literal: true

require "test_helper"

# The search of the 仕訳帳 and the 総勘定元帳 (JournalFilter): what it finds,
# what it shows of what it found, and that it reads anything it is sent.
class JournalSearchTest < ActionDispatch::IntegrationTest
  setup do
    sign_in
    @fiscal_year = book.fiscal_years.create!(year: 2028)
    @desk = create_expense(description: "机", amount: 10_000, business_ratio: 80, payee: "家具のサンプル", date: Date.new(2028, 1, 5))
    @paper = create_expense(description: "コピー用紙", amount: 2_000, payee: "ＡＢＣ文具", date: Date.new(2028, 2, 10))
    @train = create_expense(description: "電車", amount: 2_000, category: :transportation, date: Date.new(2028, 3, 20))
    @manual = @fiscal_year.journal_entries.create!(date: Date.new(2028, 2, 28), description: "振替 abc", lines_attributes: [
      { account: account("101"), side: :debit, amount: 50_000 }, { account: account("102"), side: :credit, amount: 50_000 }
    ])
  end

  # --- 仕訳帳

  test "without a search the whole year is listed, with the 支払先 under the 摘要 of the entries that have one" do
    get fiscal_year_journal_entries_url(@fiscal_year)

    assert_equal 4, found.size
    assert_select "tr#entry-#{number(@desk)} td div.text-muted", text: "家具のサンプル"
    assert_select "tr#entry-#{number(@train)} td div.text-muted", count: 0
    assert_select "tr#entry-#{number(@desk)} td span[lang=ja]", text: "経費: 机" # the 摘要 is as it was
    assert_select "#journal-search-count", count: 0
    assert_equal [ 1 ], book.ledger_versions.of_entries.group(:record_number).count.values.uniq, "showing a 支払先 corrected nothing"
  end

  test "by date: a range, either end alone, and the wrong way round finds nothing" do
    assert_equal [ @paper, @manual ].map { |it| number(it) }, search(date_from: "2028-02-01", date_to: "2028-02-29")
    assert_equal [ @manual, @train ].map { |it| number(it) }, search(date_from: "2028-02-28")
    assert_equal [ number(@desk) ], search(date_to: "2028/1/31")
    assert_empty search(date_from: "2028-03-01", date_to: "2028-01-01")
    assert_select "p", text: "条件に合う仕訳はありません。"
    assert_select "#journal-search-count", text: "0件が該当（全4件）"
  end

  test "by amount: an entry matches when any of its lines does" do
    assert_equal [ number(@desk) ], search(amount_min: "8000", amount_max: "8000") # its 雑費 line, 80% of 10,000
    assert_equal [ number(@desk), number(@paper), number(@train) ], search(amount_max: "2,000") # the desk's 事業主貸 line is 2,000
    assert_equal [ number(@manual) ], search(amount_min: "１２,０００") # full-width digits, as typed
    assert_select "tr#entry-#{number(@manual)}"
  end

  test "by text: the 摘要 or the expense's 支払先, whatever the case and width" do
    assert_equal [ number(@paper), number(@manual) ], search(q: "ABC") # ＡＢＣ文具 the payee, and 振替 abc
    assert_equal [ number(@desk) ], search(q: "家具")
    assert_equal [ number(@train) ], search(q: "電車")
    assert_empty search(q: "どこにもない")
  end

  test "by 伝票番号, and everything together" do
    assert_equal [ number(@paper) ], search(entry_number: number(@paper))
    assert_equal [ number(@paper) ], search(q: "abc", amount_max: "5000", date_from: "2028-02-01", date_to: "2028-02-28", entry_number: number(@paper))
    assert_empty search(q: "abc", entry_number: number(@desk))
    assert_select "#journal-search input[name=q][value=abc]"
    assert_select "#journal-search input[name=entry_number][value=?]", number(@desk).to_s
    assert_select "#journal-search a[href=?]", fiscal_year_journal_entries_path(@fiscal_year), text: "条件をクリア"
  end

  test "anything can be sent: what makes no sense is left out, and the page still comes" do
    [ { date_from: "not a date", date_to: "2028-13-45", amount_min: "abc", amount_max: "-5", entry_number: "1 OR 1=1" },
      { q: [ "a", "b" ], date_from: { year: 2028 }, amount_min: [ 1 ], entry_number: { a: 1 } },
      { amount_min: "9" * 40, entry_number: "9" * 40, q: "あ" * 5_000 },
      { date_from: "", date_to: " ", q: "  ", amount_min: "", entry_number: "" } ].each_with_index do |params, index|
      get fiscal_year_journal_entries_url(@fiscal_year), params: params
      assert_response :success
      assert_equal index == 2 ? 0 : 4, found.size, params.inspect # only the 5,000 あ are a search, and find nothing
    end

    get fiscal_year_journal_entries_url(@fiscal_year), params: { q: "\xFF\xFE".dup.force_encoding("UTF-8") }
    assert_includes [ 200, 400 ], response.status # Rails may refuse bytes that aren't text; it must not be a 500
  end

  test "another book's entries and payees are never found" do
    theirs = create_book.fiscal_years.create!(year: 2028)
    20.times { theirs.expenses.create!(description: "他人の経費", amount: 777, payee: "他人の店", date: Date.new(2028, 1, 5)) }

    assert_empty search(q: "他人")
    assert_empty search(amount_min: "777", amount_max: "777")
    assert_empty search(entry_number: theirs.journal_entries.maximum(:number))
    assert_no_match(/他人/, response.body)
  end

  test "editing a manual entry from a searched list goes back to that list, and so does cancelling" do
    filter = { q: "abc", date_from: "2028-02-01" }
    get fiscal_year_journal_entries_url(@fiscal_year), params: filter
    edit = edit_fiscal_year_journal_entry_path(@fiscal_year, @manual, filter)
    assert_select "a[href=?]", edit

    get edit
    assert_select "form input[type=hidden][name=q][value=abc]"
    assert_select "form input[type=hidden][name=date_from][value='2028-02-01']"
    assert_select "a[href=?]", fiscal_year_journal_entries_path(@fiscal_year, filter), text: "キャンセル"

    patch fiscal_year_journal_entry_url(@fiscal_year, @manual), params: filter.merge(journal_entry: { description: "振替 abc 直し" }, amount_min: "junk", return_to: "https://example.com")
    assert_redirected_to fiscal_year_journal_entries_url(@fiscal_year, filter)
    follow_redirect!
    assert_equal [ number(@paper), number(@manual) ], found

    delete fiscal_year_journal_entry_url(@fiscal_year, @manual), params: filter
    assert_redirected_to fiscal_year_journal_entries_url(@fiscal_year, filter)
  end

  test "a manual entry is deleted from its edit page, after a confirmation: it leaves its last version, and the searched list comes back" do
    filter = { q: "abc", date_from: "2028-02-01" }
    number = @manual.number

    get edit_fiscal_year_journal_entry_url(@fiscal_year, @manual), params: filter
    assert_select "#delete-entry form[action=?]", fiscal_year_journal_entry_path(@fiscal_year, @manual) do
      assert_select "input[name=_method][value=delete]"
      assert_select "input[type=hidden][name=q][value=abc]"
      assert_select "input[type=hidden][name=date_from][value='2028-02-01']"
      assert_select "button[data-turbo-confirm=?]", "仕訳「振替 abc」を削除しますか？削除した仕訳は「削除された仕訳」に残ります。", text: "削除"
    end

    assert_difference -> { @fiscal_year.journal_entries.count }, -1 do
      delete fiscal_year_journal_entry_url(@fiscal_year, @manual), params: filter
    end
    assert_redirected_to fiscal_year_journal_entries_url(@fiscal_year, filter)
    follow_redirect!
    assert_select "p", text: "仕訳を削除しました。"
    assert_equal [ number(@paper) ], found

    last = book.ledger_versions.of(LedgerHistory::JOURNAL_ENTRY, number).last
    assert_equal [ "deleted", user.id, nil ], [ last.event, last.user_id, last.trigger_type ]
    assert_equal [ 50_000, 50_000 ], last.content["lines"].map { |line| line["amount"] }
    get deleted_journal_entries_url(year: 2028)
    assert_select "tbody a[href=?]", journal_history_path(number)
    get journal_history_url(number)
    assert_select "li", text: /削除\s*手入力/
  end

  test "an entry the app made has no delete button, and can't be deleted by its address" do
    entry = @desk.journal_entries.sole

    get edit_fiscal_year_journal_entry_url(@fiscal_year, entry)
    assert_redirected_to fiscal_year_journal_entries_url(@fiscal_year)
    assert_no_difference -> { JournalEntry.count } do
      delete fiscal_year_journal_entry_url(@fiscal_year, entry)
    end
    follow_redirect!
    assert_select "p", text: "自動生成された仕訳は削除できません。元の売上・経費を削除してください。"
  end

  # --- 総勘定元帳

  test "in the 総勘定元帳 only the shown account's lines count for an amount" do
    bank, drawings = account("102"), account("190")

    # 2,000 is the desk's 事業主貸 line: found under 事業主貸, not under 普通預金, where the desk is 10,000.
    assert_equal [ number(@paper), number(@train) ], search_ledger(bank, amount_min: "2000", amount_max: "2000")
    assert_equal [ number(@desk) ], search_ledger(drawings, amount_min: "2000", amount_max: "2000")
    assert_equal [ number(@desk) ], search_ledger(bank, q: "家具")
    assert_select "tbody td div.text-muted", text: "家具のサンプル"
  end

  test "a searched account shows each row with its true running balance, and the totals of the rows found instead of 期末残高" do
    bank = account("102")
    get general_ledger_fiscal_year_url(@fiscal_year, account_id: bank.id)
    whole = ledger_rows
    assert_equal [ -10_000, -12_000, -62_000, -64_000 ], whole.map(&:last)
    assert_select ".closing-balance td", text: "-¥64,000"

    get general_ledger_fiscal_year_url(@fiscal_year, account_id: bank.id), params: { date_from: "2028-02-01", date_to: "2028-02-29" }

    assert_equal [ [ number(@paper), -12_000 ], [ number(@manual), -62_000 ] ], ledger_rows # as in the whole list, not counted from zero
    assert_select ".closing-balance", count: 0
    assert_select ".found-totals td", text: "該当分の合計"
    assert_equal [ "¥0", "¥52,000" ], css_select(".found-totals td")[1, 2].map { |cell| cell.text.strip } # 借方, 貸方: 2,000 + 50,000
    assert_select "#journal-search-count", text: "2件が該当（全4件）"
    assert_select "#journal-search input[type=hidden][name=account_id][value=?]", bank.id.to_s
    assert_select "form[data-controller=auto-submit] input[type=hidden][name=date_from][value='2028-02-01']", 1, "another account is searched the same way"
  end

  test "a searched account leaves 前期繰越 out, and says so when nothing matches" do
    following = book.fiscal_years.create!(year: 2029)
    following.expenses.create!(description: "来年の経費", amount: 1_000, date: Date.new(2029, 1, 10))
    bank = account("102")

    get general_ledger_fiscal_year_url(following, account_id: bank.id)
    assert_select ".brought-forward td", text: "-¥64,000"

    get general_ledger_fiscal_year_url(following, account_id: bank.id), params: { q: "来年" }
    assert_select ".brought-forward", count: 0
    assert_equal [ -65_000 ], ledger_rows.map(&:last), "the balance still starts from what was brought forward"

    get general_ledger_fiscal_year_url(following, account_id: bank.id), params: { q: "どこにもない" }
    assert_select "p", text: "条件に合う取引はありません。"
    assert_select ".found-totals", count: 0
  end

  test "a search carried to an account with nothing to find can still be cleared there" do
    following = book.fiscal_years.create!(year: 2029)
    following.expenses.create!(description: "来年の経費", amount: 1_000, date: Date.new(2029, 1, 10))
    payable = account("201") # no entry in 2029
    bank = account("102")    # a balance brought forward and one entry

    get general_ledger_fiscal_year_url(following, account_id: payable.id), params: { q: "来年" }
    assert_select "form#journal-search input[name=q][value=来年]"
    assert_select "form#journal-search a[href=?]", general_ledger_fiscal_year_path(following, account_id: payable.id), text: "条件をクリア"
    assert_select "p", text: "条件に合う取引はありません。"

    # An account that only carries a balance over: found nothing, and one click shows the balance again.
    get general_ledger_fiscal_year_url(following, account_id: bank.id), params: { q: "どこにもない" }
    assert_select "form#journal-search a", text: "条件をクリア"
    assert_select ".brought-forward", count: 0
    get general_ledger_fiscal_year_url(following, account_id: bank.id)
    assert_select ".brought-forward td", text: "-¥64,000"

    get general_ledger_fiscal_year_url(following, account_id: payable.id)
    assert_select "form#journal-search", count: 0, message: "nothing to search and no search to clear"
  end

  test "when an amount search hides an entry's first line for the account, the row that is shown still has the 伝票番号" do
    cash = account("101")
    split = @fiscal_year.journal_entries.create!(date: Date.new(2028, 4, 1), description: "二行の仕訳", lines_attributes: [
      { account: cash, side: :debit, amount: 300 }, { account: cash, side: :debit, amount: 7_000 }, { account: account("102"), side: :credit, amount: 7_300 }
    ])

    get general_ledger_fiscal_year_url(@fiscal_year, account_id: cash.id), params: { amount_min: "7000", amount_max: "7000" }
    rows = css_select("tbody tr")
    assert_equal 1, rows.size
    assert_equal split.number.to_s, rows.first.at_css("td a")&.text
    assert_equal "¥7,000", rows.first.css("td")[4].text.strip

    # Unsearched, the number is on the first of the two lines only.
    get general_ledger_fiscal_year_url(@fiscal_year, account_id: cash.id)
    assert_equal [ split.number.to_s, nil ], css_select("tbody tr").to_a.last(2).map { |row| row.at_css("td a")&.text }
  end

  test "the same number of queries whether a search finds few entries or many" do
    count = ->(params) { queries { get fiscal_year_journal_entries_url(@fiscal_year), params: params } }
    few = [ count.({}), count.(q: "机") ]
    40.times { |time| create_expense(description: "机#{time}", amount: 1_000 + time, payee: "店#{time}") }

    assert_equal few, [ count.({}), count.(q: "机") ]
    assert_equal 41, found.size
  end

  private

  def create_expense(**attributes)
    @fiscal_year.expenses.create!({ description: "設備", amount: 10_000, category: :other, date: Date.new(2028, 7, 1) }.merge(attributes))
  end

  def account(code) = book.accounts.find_by!(code: code)

  def number(record) = record.is_a?(JournalEntry) ? record.number : record.journal_entries.sole.number

  # The 伝票番号 the 仕訳帳 lists, in its order.
  def found = css_select("tr[id^=entry-]").map { |row| row["id"].delete_prefix("entry-").to_i }

  def search(**params)
    get fiscal_year_journal_entries_url(@fiscal_year), params: params
    assert_response :success
    found
  end

  # [伝票番号, 残高] of each row the 総勘定元帳 lists.
  def ledger_rows
    css_select("tbody tr:not(.brought-forward)").map do |row|
      [ row.at_css("td a")&.text.to_i, row.css("td").last.text.delete("¥,").to_i ]
    end.then { |rows| rows.all? { |entry, _| entry.positive? } ? rows : flunk("a row without its number") }
  end

  def search_ledger(ledger_account, **params)
    get general_ledger_fiscal_year_url(@fiscal_year, account_id: ledger_account.id), params: params
    assert_response :success
    ledger_rows.map(&:first)
  end

  def queries(&block)
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
    count
  end
end
