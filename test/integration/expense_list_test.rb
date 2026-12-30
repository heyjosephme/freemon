# frozen_string_literal: true

require "test_helper"

class ExpenseListTest < ActionDispatch::IntegrationTest
  setup { sign_in }

  test "online purchases are marked, and in-person ones are flagged until a receipt is attached" do
    fiscal_year = book.fiscal_years.create!(year: 2099)
    fiscal_year.expenses.create!(description: "クラウド", amount: 1_300, category: :software, purchase_channel: :online,
                                 date: Date.new(2099, 1, 1))
    fiscal_year.expenses.create!(description: "コーヒー", amount: 450, category: :other, date: Date.new(2099, 1, 2))
    fiscal_year.expenses.create!(description: "文房具", amount: 880, category: :other, date: Date.new(2099, 1, 3),
                                 receipts: [ { io: StringIO.new("%PDF-1.4"), filename: "r.pdf", content_type: "application/pdf" } ])

    get fiscal_year_expenses_url(fiscal_year)

    cells = css_select("td").map(&:text).to_h { |text| [ text[/クラウド|コーヒー|文房具/], text ] }
    assert_match "(オンライン)", cells["クラウド"]
    assert_no_match "要領収書", cells["クラウド"]
    assert_match "(要領収書)", cells["コーヒー"]
    assert_no_match "要領収書", cells["文房具"]
  end

  test "assets show their method and this year's share, and later years add it to their total" do
    bought = book.fiscal_years.create!(year: 2098)
    bought.expenses.create!(description: "PC", amount: 500_000, category: :equipment, kind: :asset,
                            accounting_method: :normal_depreciation, useful_life: 4, date: Date.new(2098, 7, 15))
    following = book.fiscal_years.create!(year: 2099)
    following.expenses.create!(description: "コーヒー", amount: 1_000, category: :other, date: Date.new(2099, 1, 2))

    get fiscal_year_expenses_url(bought)
    assert_match "(資産・定額法4年)", response.body
    assert_select "tbody td", text: "¥500,000本年の償却 ¥62,500"
    assert_select "tfoot tr", text: /合計（支払額）\s*¥500,000/
    assert_select "tfoot tr", text: /経費計上額（按分・償却後）\s*¥62,500/

    get fiscal_year_expenses_url(following)
    assert_select "tfoot td", text: "前年以前に取得した資産の減価償却"
    assert_select "tfoot td", text: "¥125,000"
    assert_select "tfoot tr", text: /合計（支払額）\s*¥1,000/
    assert_select "tfoot tr", text: /経費計上額（按分・償却後）\s*¥126,000/
  end

  test "an amount stands alone unless the year deducts something else" do
    fiscal_year = book.fiscal_years.create!(year: 2099)
    fiscal_year.expenses.create!(description: "コーヒー", amount: 1_000, category: :other, date: Date.new(2099, 1, 2))

    get fiscal_year_expenses_url(fiscal_year)
    assert_equal %w[日付 内容 カテゴリ 金額] + [ "" ], css_select("thead th").map { |th| th.text.strip }
    assert_select "tbody td", text: "¥1,000"
    assert_select "tbody td:nth-child(4) div", count: 0
    assert_select "tfoot tr", count: 1
    assert_select "tfoot tr", text: /合計\s*¥1,000/

    fiscal_year.expenses.create!(description: "電気代", amount: 12_000, category: :utilities, business_ratio: 50,
                                 date: Date.new(2099, 1, 3))
    # 定額法 4年 from July: 500,000 × 0.250 × 6/12 = 62,500, of which 60% = 37,500
    fiscal_year.expenses.create!(description: "PC", amount: 500_000, category: :equipment, kind: :asset, business_ratio: 60,
                                 accounting_method: :normal_depreciation, useful_life: 4, date: Date.new(2099, 7, 15))

    get fiscal_year_expenses_url(fiscal_year)
    assert_select "tbody td", text: "¥1,000"
    assert_select "tbody td", text: "¥12,000按分50% → ¥6,000"
    assert_select "tbody td", text: "¥500,000本年の償却 ¥62,500 × 60% → ¥37,500"
    assert_select "tfoot tr", text: /合計（支払額）\s*¥513,000/
    assert_select "tfoot tr", text: /経費計上額（按分・償却後）\s*¥44,500/
  end
end

class ExpenseListFilterTest < ActionDispatch::IntegrationTest
  setup do
    sign_in
    @bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567").account
    @year = book.fiscal_years.create!(year: 2099)
    @coffee = @year.expenses.create!(description: "コーヒー豆", amount: 1_000, category: :other, date: Date.new(2099, 1, 5))
    @power = @year.expenses.create!(description: "電気代", amount: 12_000, category: :utilities, business_ratio: 50,
                                    purchase_channel: :online, payment_account: @bank, date: Date.new(2099, 2, 3))
    @cloud = @year.expenses.create!(description: "クラウド ＡＷＳ", amount: 3_000, category: :software,
                                    purchase_channel: :online, payment_account: @bank, date: Date.new(2099, 2, 20))
  end

  test "the list has one row of search and filters, a GET form that works without JavaScript" do
    get fiscal_year_expenses_url(@year)

    assert_select "form[method=get][action=?][data-controller='auto-submit']", fiscal_year_expenses_path(@year) do
      assert_select "input[type=search][name=q]"
      assert_select "select[name=month][data-action='change->auto-submit#submit'] option", count: 13
      assert_select "select[name=category] option", count: Expense::CATEGORY_ORDER.size + 1
      assert_select "select[name=payment_account_id] option", text: "事業用口座（事業用）"
      assert_select "select[name=payment_account_id] option[value=none]", text: "支払元の記録なし" # コーヒー豆 has none
      assert_select "select[name=needs] option", count: 4
      assert_select "details:not([open]) input[name=amount_min]"
      assert_select "details input[name=amount_max]"
      assert_select "button[type=submit]", text: "絞り込む"
    end
    assert_select "#filter-summary", count: 0
    assert_select "tbody tr", count: 3
  end

  test "no 支払元: a book without bank accounts reads the form's own label, a book with them 支払元の記録なし" do
    # This book has a bank account, so its form has no blank choice; コーヒー豆 has no 支払元.
    get fiscal_year_expenses_url(@year)
    assert_select "select[name=payment_account_id] option[value=none]", text: "支払元の記録なし"
    get new_fiscal_year_expense_url(@year)
    assert_select "select[name='expense[payment_account_id]'] option[value='']", count: 0

    sign_in(other = create_user)
    plain = create_book(user: other).fiscal_years.create!(year: 2099)
    plain.expenses.create!(description: "切手", amount: 840, date: Date.new(2099, 1, 5))

    get new_fiscal_year_expense_url(plain)
    blank = css_select("select[name='expense[payment_account_id]'] option[value='']").sole.text
    assert_equal "普通預金（口座の指定なし）", blank

    get fiscal_year_expenses_url(plain)
    assert_select "select[name=payment_account_id] option[value=none]", text: blank
    assert_no_match "支払元の記録なし", response.body

    get fiscal_year_expenses_url(plain, payment_account_id: "none")
    assert_select "select[name=payment_account_id] option[selected][value=none]", text: blank
    assert_equal %w[切手], listed
  end

  test "a filtered list shows its matches, their count, a way to clear, and what was chosen" do
    get fiscal_year_expenses_url(@year, q: "aws", month: "2", category: "software", payment_account_id: @bank.id, amount_min: "3000")

    assert_select "tbody tr", count: 1
    assert_select "tbody td", text: /クラウド/
    assert_select "#filter-summary", text: /1件が該当/
    assert_select "#filter-summary a[href=?]", fiscal_year_expenses_path(@year), text: "条件をクリア"
    assert_select "input[name=q][value=aws]"
    assert_select "select[name=month] option[selected][value='2']"
    assert_select "select[name=category] option[selected][value=software]"
    assert_select "select[name=payment_account_id] option[selected][value='#{@bank.id}']"
    assert_select "details[open] input[name=amount_min][value='3000']"
  end

  test "unfiltered, the footer is the year's: with the depreciation carried over from earlier years" do
    earlier = book.fiscal_years.create!(year: 2098)
    earlier.expenses.create!(description: "PC", amount: 500_000, category: :equipment, kind: :asset,
                             accounting_method: :normal_depreciation, useful_life: 4, date: Date.new(2098, 7, 15))

    get fiscal_year_expenses_url(@year, sort: "amount") # sorting alone is not a filter

    # 1,000 + 12,000 + 3,000 paid; 1,000 + 6,000 + 3,000 deducted, plus the PC's 125,000 for the year
    assert_select "tfoot tr", count: 3
    assert_select "tfoot tr", text: /合計（支払額）\s*¥16,000/
    assert_select "tfoot td", text: "前年以前に取得した資産の減価償却"
    assert_select "tfoot tr", text: /経費計上額（按分・償却後）\s*¥135,000/
    assert_select "#filter-summary", count: 0
  end

  test "filtered, the footer totals the matching rows only and leaves the carried-over depreciation out" do
    earlier = book.fiscal_years.create!(year: 2098)
    earlier.expenses.create!(description: "PC", amount: 500_000, category: :equipment, kind: :asset,
                             accounting_method: :normal_depreciation, useful_life: 4, date: Date.new(2098, 7, 15))

    get fiscal_year_expenses_url(@year, month: "2")

    # 12,000 + 3,000 paid; 12,000 × 50% + 3,000 deducted
    assert_select "tfoot tr", count: 2
    assert_select "tfoot tr", text: /絞り込み結果の合計（支払額）\s*¥15,000/
    assert_select "tfoot tr", text: /絞り込み結果の経費計上額（按分・償却後）\s*¥9,000/
    assert_select "tfoot", text: /前年以前/, count: 0

    get fiscal_year_expenses_url(@year, category: "software")
    assert_select "tfoot tr", count: 1
    assert_select "tfoot tr", text: /絞り込み結果の合計\s*¥3,000/
  end

  test "no matches says so and offers to clear, which is not the empty year's message" do
    get fiscal_year_expenses_url(@year, q: "見つからない", sort: "amount")

    assert_select "table", count: 0
    assert_select "#no-matches", text: /条件に合う経費はありません。/
    assert_select "#no-matches a[href=?]", fiscal_year_expenses_path(@year, sort: "amount", dir: "desc"), text: "条件をクリア"
    assert_select "input[name=q][value='見つからない']"
    assert_no_match "経費がまだ登録されていません。", response.body

    get fiscal_year_expenses_url(book.fiscal_years.create!(year: 2098))
    assert_match "経費がまだ登録されていません。", response.body
    assert_select "form[method=get]", count: 0
  end

  test "the date and amount headings are sort links that keep the filters and say the direction" do
    get fiscal_year_expenses_url(@year, month: "2")

    assert_equal %w[クラウド 電気代], listed
    assert_select "th[aria-sort=descending] a[href=?]", fiscal_year_expenses_path(@year, month: 2, sort: "date", dir: "asc"), text: "日付"
    assert_select "th:not([aria-sort]) a[href=?]", fiscal_year_expenses_path(@year, month: 2, sort: "amount", dir: "desc"), text: "金額"

    get fiscal_year_expenses_url(@year, month: "2", sort: "amount", dir: "asc")

    assert_equal %w[クラウド 電気代], listed
    assert_select "th[aria-sort=ascending] a[href=?]", fiscal_year_expenses_path(@year, month: 2, sort: "amount", dir: "desc"), text: "金額"
    assert_select "th:not([aria-sort]) a", text: "日付"
    assert_select "form input[type=hidden][name=sort][value=amount]"
    assert_select "form input[type=hidden][name=dir][value=asc]"

    get fiscal_year_expenses_url(@year, sort: "amount")
    assert_equal %w[電気代 クラウド コーヒー豆], listed
  end

  test "invalid values are ignored" do
    get fiscal_year_expenses_url(@year, month: "13", category: "x", payment_account_id: "0", amount_min: "abc", needs: "all",
                                 sort: "id", dir: "up", q: { a: "b" })

    assert_response :success
    assert_select "tbody tr", count: 3
    assert_select "#filter-summary", count: 0
  end

  test "edit, update, a failed update, cancel and delete all come back to the same filtered list" do
    filters = { q: "クラウド", month: 2, sort: "amount", dir: "asc" }
    list = fiscal_year_expenses_path(@year, filters)

    get fiscal_year_expenses_url(@year, filters.merge(junk: "x", return_to: "https://example.com/"))
    assert_select "a[href=?]", edit_fiscal_year_expense_path(@year, @cloud, filters), text: "編集"
    assert_select "form[action=?]", fiscal_year_expense_path(@year, @cloud) do
      assert_select "input[type=hidden][name=q][value='クラウド']"
      assert_select "input[type=hidden][name=month][value='2']"
      assert_select "input[type=hidden][name=sort][value=amount]"
      assert_select "input[name=junk]", count: 0
    end

    get edit_fiscal_year_expense_url(@year, @cloud, filters)
    assert_select "a[href=?]", list, text: "キャンセル"
    assert_select "form input[type=hidden][name=q][value='クラウド']"
    assert_select "form input[type=hidden][name=dir][value=asc]"

    patch fiscal_year_expense_url(@year, @cloud), params: { expense: { amount: "" }, **filters }
    assert_response :unprocessable_entity
    assert_select "a[href=?]", list, text: "キャンセル"
    assert_select "form input[type=hidden][name=month][value='2']"

    patch fiscal_year_expense_url(@year, @cloud), params: { expense: { amount: 3_300 }, **filters }
    assert_redirected_to list
    assert_equal 3_300, @cloud.reload.amount

    delete fiscal_year_expense_url(@year, @cloud), params: filters
    assert_redirected_to list
    assert_not Expense.exists?(@cloud.id)
  end

  test "the list is rebuilt from the whitelisted filters, never from a URL in the params" do
    patch fiscal_year_expense_url(@year, @cloud),
          params: { expense: { amount: 3_300 }, month: "2", needs: "bogus", return_to: "https://example.com/", back_path: "https://example.com/" }
    assert_redirected_to fiscal_year_expenses_path(@year, month: 2)

    patch fiscal_year_expense_url(@year, @cloud), params: { expense: { amount: 3_400 }, month: "2", return_to: "dashboard" }
    assert_redirected_to fiscal_year_path(@year)

    delete fiscal_year_expense_url(@year, @cloud)
    assert_redirected_to fiscal_year_expenses_path(@year)
  end

  test "the dashboard's 要領収書 note opens the list with just those expenses" do
    get fiscal_year_url(@year)
    assert_select "#catch-up a[href=?]", fiscal_year_expenses_path(@year, needs: "receipt")

    get fiscal_year_expenses_url(@year, needs: "receipt")
    assert_equal %w[コーヒー豆], listed
    assert_select "select[name=needs] option[selected][value=receipt]", text: "要領収書"
  end

  test "another book's payment account filters nothing and shows nothing of that book" do
    theirs = create_book
    their_bank = theirs.bank_accounts.create!(label: "よその口座", bank_name: "よその銀行", number: "1111111").account
    theirs.fiscal_years.create!(year: 2099).expenses.create!(description: "よその経費", amount: 999, date: Date.new(2099, 1, 1),
                                                           payment_account: their_bank)

    get fiscal_year_expenses_url(@year, payment_account_id: their_bank.id)

    assert_response :success
    assert_equal %w[クラウド 電気代 コーヒー豆], listed
    assert_select "#filter-summary", count: 0
    assert_no_match "よその", response.body
    assert_select "option[value='#{their_bank.id}']", count: 0
  end

  test "the 支払先 is a small line under the description, only where there is one" do
    @cloud.update!(payee: "くもの上ホスティング")

    get fiscal_year_expenses_url(@year)

    assert_select "tbody td:nth-child(2) div.text-muted", count: 1, text: "くもの上ホスティング"
    assert_equal %w[日付 内容 カテゴリ 金額] + [ "" ], css_select("thead th").map { |th| th.text.strip }
    assert_select "input[name=q][placeholder=?]", "内容・支払先で検索"

    get fiscal_year_expenses_url(@year, q: "ホスティング")
    assert_equal %w[クラウド], listed
  end

  test "the date range sits with the amounts under その他の条件, open when either is in use" do
    get fiscal_year_expenses_url(@year)
    assert_select "details:not([open]) input[type=date][name=date_from]:not([value])"
    assert_select "details:not([open]) input[type=date][name=date_to]"

    get fiscal_year_expenses_url(@year, date_from: "2099-02-01", date_to: "2099-02-10", month: "1")
    assert_select "details[open] input[name=date_from][value='2099-02-01']"
    assert_select "details[open] input[name=date_to][value='2099-02-10']"
    assert_select "select[name=month] option[selected]", count: 0 # the range replaced the month
    assert_select "select[name=month][disabled] option[value='']", text: "期間を指定中"
    assert_select "select:not([disabled])", count: 3 # only the month
    assert_equal %w[電気代], listed
    assert_select "th a[href=?]", fiscal_year_expenses_path(@year, date_from: "2099-02-01", date_to: "2099-02-10", sort: "amount", dir: "desc")

    get fiscal_year_expenses_url(@year, date_to: "2099-01-31")
    assert_equal %w[コーヒー豆], listed
    assert_select "select[name=month][disabled]" # one end is a range too

    get fiscal_year_expenses_url(@year, month: "2", amount_min: "1")
    assert_select "select[name=month]:not([disabled]) option[value='']", text: "月: すべて"
    assert_select "select[name=month] option[selected][value='2']"

    get fiscal_year_expenses_url(@year, date_from: "2099-03-01", date_to: "2099-01-01")
    assert_select "#no-matches"

    get fiscal_year_expenses_url(@year, date_from: "2099-02-31", date_to: "soon")
    assert_select "tbody tr", count: 3
    assert_select "select[name=month]:not([disabled])" # no valid date, no range
    assert_select "#filter-summary", count: 0
  end

  test "the edit form's hidden fields are named as the filter reads them, underscores and all" do
    filters = { payment_account_id: @bank.id, amount_min: 1_000, amount_max: 5_000, date_from: "2099-02-01", date_to: "2099-02-28" }

    get edit_fiscal_year_expense_url(@year, @cloud, filters)

    hidden = css_select("form[action='#{fiscal_year_expense_path(@year, @cloud)}'] input[type=hidden]").to_h { |input| [ input["name"], input["value"] ] }
    assert_equal({ "payment_account_id" => @bank.id.to_s, "amount_min" => "1000", "amount_max" => "5000",
                   "date_from" => "2099-02-01", "date_to" => "2099-02-28" }, hidden.slice(*filters.keys.map(&:to_s)))
    assert_empty hidden.keys.grep(/-/)

    # Sent back as the browser would send them, they lead to the same list.
    patch fiscal_year_expense_url(@year, @cloud), params: { expense: { amount: 3_300 }, **hidden.slice(*filters.keys.map(&:to_s)) }
    assert_redirected_to fiscal_year_expenses_path(@year, filters)

    patch fiscal_year_expense_url(@year, @cloud), params: { expense: { amount: "" }, **filters }
    assert_response :unprocessable_entity
    assert_select "form input[type=hidden][name=payment_account_id][value='#{@bank.id}']"
    assert_select "form input[type=hidden][name=amount_max][value='5000']"
  end

  test "the date range comes back after edit, cancel, update, a failed update and delete, with the other filters" do
    @cloud.update!(payee: "くもの上ホスティング")
    filters = { q: "ホスティング", date_from: "2099-02-01", date_to: "2099-02-28", amount_min: 1_000 }
    list = fiscal_year_expenses_path(@year, filters)

    get fiscal_year_expenses_url(@year, filters.merge(month: "2"))
    assert_select "a[href=?]", edit_fiscal_year_expense_path(@year, @cloud, filters), text: "編集"
    assert_select "form[action=?] input[type=hidden][name=date_from][value='2099-02-01']", fiscal_year_expense_path(@year, @cloud)

    get edit_fiscal_year_expense_url(@year, @cloud, filters)
    assert_select "a[href=?]", list, text: "キャンセル"
    assert_select "form input[type=hidden][name=date_to][value='2099-02-28']"

    patch fiscal_year_expense_url(@year, @cloud), params: { expense: { amount: "" }, **filters }
    assert_response :unprocessable_entity
    assert_select "form input[type=hidden][name=date_from][value='2099-02-01']"

    patch fiscal_year_expense_url(@year, @cloud), params: { expense: { amount: 3_300 }, **filters }
    assert_redirected_to list

    delete fiscal_year_expense_url(@year, @cloud), params: filters
    assert_redirected_to list
  end

  private

  # The descriptions in the table, top to bottom (their first word).
  def listed = css_select("tbody tr td:nth-child(2)").map { |cell| cell.text[/\A[^\s(]+/] }
end
