# frozen_string_literal: true

require "test_helper"

# 支払元, 入金 and 期首残高 on the screen: the forms that set them, the lists
# and the dashboard that show what is unpaid, and the opening balances page.
class MoneyAccountsTest < ActionDispatch::IntegrationTest
  setup do
    sign_in
    @fiscal_year = book.fiscal_years.create!(year: 2099)
    @bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567")
    @net = book.bank_accounts.create!(label: "ネット銀行", bank_name: "サンプルネット銀行", number: "7654321")
  end

  # --- 支払元

  test "the expense form offers the bank accounts, 現金 and 事業主借, starting on the default bank account" do
    get new_fiscal_year_expense_url(@fiscal_year)

    assert_select "label[for=expense_payment_account_id]", text: "支払元"
    assert_equal [ "事業用", "ネット銀行", "現金", "事業主借（個人のお金・個人のカード）" ], css_select("#expense_payment_account_id option").map(&:text)
    assert_select "#expense_payment_account_id option[selected]", text: "事業用"
  end

  test "an expense is saved with the 支払元 chosen, and posts there" do
    post fiscal_year_expenses_url(@fiscal_year), params: { expense: expense_params(payment_account_id: book.cash_account.id) }

    expense = @fiscal_year.expenses.sole
    assert_equal "現金", expense.payment_account.name
    assert_equal "現金", expense.journal_entries.sole.credit_lines.sole.account.name
  end

  test "an expense from before 支払元 keeps none when its form is saved as shown" do
    old = @fiscal_year.expenses.create!(description: "以前の経費", amount: 1_000, date: Date.new(2099, 4, 1))

    get edit_fiscal_year_expense_url(@fiscal_year, old)
    assert_select "#expense_payment_account_id option[selected][value='']", text: "普通預金（口座の指定なし）"

    patch fiscal_year_expense_url(@fiscal_year, old), params: { expense: expense_params(description: "直した経費", payment_account_id: "") }
    assert_nil old.reload.payment_account
    assert_equal "普通預金", old.journal_entries.sole.credit_lines.sole.account.name
  end

  test "a book without bank accounts starts on 現金 and offers the plain 普通預金" do
    [ @bank, @net ].each(&:destroy!)

    get new_fiscal_year_expense_url(@fiscal_year)

    assert_equal [ "普通預金（口座の指定なし）", "現金", "事業主借（個人のお金・個人のカード）" ], css_select("#expense_payment_account_id option").map(&:text)
    assert_select "#expense_payment_account_id option[selected]", text: "現金"
  end

  test "the dashboard's quick-add row has 支払元 and remembers the last one used, like the date" do
    get fiscal_year_url(@fiscal_year)
    assert_select "#quick-add-expense select[name='expense[payment_account_id]'] option[selected]", text: "事業用"

    post fiscal_year_expenses_url(@fiscal_year), params: { return_to: "dashboard", expense: expense_params(payment_account_id: @net.account.id) }
    follow_redirect!
    assert_select "#quick-add-expense select[name='expense[payment_account_id]'] option[selected]", text: "ネット銀行"

    get fiscal_year_url(@fiscal_year) # the next visit starts on the default again
    assert_select "#quick-add-expense select[name='expense[payment_account_id]'] option[selected]", text: "事業用"
  end

  test "a 定期経費 can name its 支払元 or follow the default" do
    get new_recurring_expense_url
    assert_equal [ "既定の口座（登録するときの既定）", "事業用", "ネット銀行", "現金", "事業主借（個人のお金・個人のカード）" ],
                 css_select("#recurring_expense_payment_account_id option").map(&:text)

    post recurring_expenses_url, params: { recurring_expense: { description: "回線", amount: 6_000, category: "communication", business_ratio: 100,
                                                                 interval_months: 1, starts_on: "2099-01-27", payment_account_id: @net.account.id } }
    assert_equal @net.account, book.recurring_expenses.sole.payment_account

    post record_recurring_expense_url(book.recurring_expenses.sole), params: { month: "2099-01-01" }
    assert_equal @net.account, @fiscal_year.expenses.sole.payment_account
  end

  # --- 入金

  test "a new sale's form starts as 入金済み, into the default bank account" do
    get new_fiscal_year_revenue_url(@fiscal_year)

    assert_select "#receipt-fields legend", text: "入金"
    assert_select "input[type=checkbox][name='revenue[marked_received]'][checked]"
    assert_select "input[name='revenue[received_on]']:not([value])" # blank: the day of the sale
    assert_equal %w[事業用 ネット銀行 現金], css_select("#revenue_deposit_account_id option").map(&:text)
    assert_select "#revenue_deposit_account_id option[selected]", text: "事業用"
  end

  test "ticked, a sale is received on its own date unless another is given; unticked, it isn't received" do
    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: revenue_params(client_name: "当日", marked_received: "1", received_on: "") }
    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: revenue_params(client_name: "翌月", marked_received: "1", received_on: "2099-05-31") }
    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: revenue_params(client_name: "まだ", marked_received: "0", received_on: "2099-05-31") }

    received = @fiscal_year.revenues.order(:id).to_h { |revenue| [ revenue.client_name, revenue.received_on ] }
    assert_equal({ "当日" => Date.new(2099, 4, 30), "翌月" => Date.new(2099, 5, 31), "まだ" => nil }, received)
    assert_equal [ @bank.account ], @fiscal_year.revenues.map(&:deposit_account).uniq
  end

  test "a date of receipt before the sale is refused under its field" do
    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: revenue_params(marked_received: "1", received_on: "2099-04-01") }

    assert_response :unprocessable_entity
    assert_select "p.text-negative", text: "入金日は売上の日付以降にしてください"
    assert_select "input[type=checkbox][name='revenue[marked_received]'][checked]"
  end

  test "the sales list shows which sales are unpaid, and one button marks a sale received today" do
    paid = @fiscal_year.revenues.create!(client_name: "入金済みの取引先", amount: 110_000, date: Date.new(2099, 3, 31), received_on: Date.new(2099, 4, 30))
    unpaid = @fiscal_year.revenues.create!(client_name: "未入金の取引先", amount: 220_000, withholding_tax: 20_420, date: Date.new(2099, 4, 30))

    get fiscal_year_revenues_url(@fiscal_year)
    assert_select "td", text: "04/30" # when the first was paid
    assert_select "td span", text: "未入金", count: 1
    assert_select "tfoot td", text: "未入金 ¥199,580" # 220,000 − 20,420
    assert_select "form[action=?] button", receive_fiscal_year_revenue_path(@fiscal_year, unpaid), text: "入金済みにする"
    assert_select "form[action=?]", receive_fiscal_year_revenue_path(@fiscal_year, paid), count: 0

    travel_to Date.new(2099, 6, 3) do
      post receive_fiscal_year_revenue_url(@fiscal_year, unpaid)
    end
    assert_redirected_to fiscal_year_revenues_url(@fiscal_year)
    assert_equal "「未入金の取引先」の売上を 6/3 の入金として記録しました。", flash[:notice]
    assert_equal [ Date.new(2099, 6, 3), @bank.account ], unpaid.reload.then { |revenue| [ revenue.received_on, revenue.deposit_account ] }

    # Pressing it again (a second tab) changes nothing.
    travel_to(Date.new(2099, 7, 1)) { post receive_fiscal_year_revenue_url(@fiscal_year, unpaid) }
    assert_equal Date.new(2099, 6, 3), unpaid.reload.received_on
  end

  test "the dashboard's catch-up lists unpaid sales of this and earlier years, and says which are past their 支払期限" do
    earlier = book.fiscal_years.create!(year: 2098)
    old = earlier.revenues.create!(client_name: "去年の取引先", amount: 330_000, date: Date.new(2098, 12, 20))
    overdue = invoiced_sale(issued_on: Date.new(2099, 4, 30), due_on: Date.new(2099, 5, 31))
    @fiscal_year.revenues.create!(client_name: "入金済みの取引先", amount: 110_000, date: Date.new(2099, 3, 31), received_on: Date.new(2099, 3, 31))

    travel_to Date.new(2099, 6, 10) do
      get fiscal_year_url(@fiscal_year)
    end

    assert_select "#unreceived-sales h3", text: "未入金の売上 2件"
    assert_select "#unreceived-sales li", count: 2
    assert_select "#unreceived-sales li", text: /2098年12月.*去年の取引先.*¥330,000/m
    assert_select "#unreceived-sales li", text: /04\/30.*請求先株式会社.*期限超過（5\/31）.*¥55,000/m
    assert_select "#unreceived-sales form[action=?] button", receive_fiscal_year_revenue_path(earlier, old), text: "入金済みにする"
    assert_select "#unreceived-sales", text: /入金済みの取引先/, count: 0

    # From the dashboard, the button comes back to the dashboard.
    travel_to Date.new(2099, 6, 10) do
      post receive_fiscal_year_revenue_url(@fiscal_year, overdue), headers: { "HTTP_REFERER" => fiscal_year_url(@fiscal_year) }
    end
    assert_redirected_to fiscal_year_url(@fiscal_year)
    assert_equal Date.new(2099, 6, 10), overdue.reload.received_on

    # Last year's dashboard doesn't list this year's.
    travel_to(Date.new(2099, 6, 10)) { get fiscal_year_url(earlier) }
    assert_select "#unreceived-sales li", count: 1
  end

  test "a month whose sale hasn't been paid is not a month without sales" do
    travel_to Date.new(2099, 6, 10) do
      @fiscal_year.revenues.create!(client_name: "取引先", amount: 110_000, date: Date.new(2099, 2, 28), received_on: Date.new(2099, 2, 28))
      @fiscal_year.revenues.create!(client_name: "取引先", amount: 110_000, date: Date.new(2099, 3, 31)) # unpaid
      @fiscal_year.revenues.create!(client_name: "取引先", amount: 110_000, date: Date.new(2099, 5, 31), received_on: Date.new(2099, 6, 5))

      get fiscal_year_url(@fiscal_year)

      assert_select "#catch-up li", text: /売上の入力がない月: 4月\s*売上を追加/ # not March, and not May (paid in June)
    end
  end

  test "複製 copies the 入金先 and counts as received on the copy's date" do
    source = @fiscal_year.revenues.create!(client_name: "取引先", amount: 110_000, date: Date.new(2099, 3, 31), received_on: Date.new(2099, 4, 30), deposit_account: @net.account)

    get new_fiscal_year_revenue_url(@fiscal_year, from_revenue: source.id), headers: { "Turbo-Frame" => Views::Revenues::CopyRow.frame_id(source) }
    assert_select "input[type=hidden][name='revenue[marked_received]'][value='1']"
    assert_select "input[type=hidden][name='revenue[deposit_account_id]'][value=?]", @net.account.id.to_s

    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: { client_name: "取引先", amount: 110_000, date: "2099-04-30", marked_received: "1", deposit_account_id: @net.account.id } }
    assert_equal [ Date.new(2099, 4, 30), @net.account ], @fiscal_year.revenues.order(:id).last.then { |copy| [ copy.received_on, copy.deposit_account ] }
  end

  # --- the one-time note for books that had sales before 入金

  test "a book whose sales predate 入金 is told once, until the note is dismissed" do
    get fiscal_year_url(@fiscal_year)
    assert_select "#received-notice", count: 0

    book.update!(received_notice: true)
    get fiscal_year_url(@fiscal_year)
    assert_select "#received-notice p", text: "これまでの売上は、売上日に入金されたものとして記録しました"
    assert_select "#received-notice p", text: /その日付で普通預金に入金済みとしています/

    post dismiss_received_notice_book_url(book), headers: { "HTTP_REFERER" => fiscal_year_url(@fiscal_year) }
    assert_redirected_to fiscal_year_url(@fiscal_year)
    follow_redirect!
    assert_select "#received-notice", count: 0
    assert_not book.reload.received_notice
  end

  # --- 期首残高

  test "the earliest year's 設定 links to 期首残高; a later year says they carry over" do
    earliest = book.fiscal_years.create!(year: 2098)

    get edit_fiscal_year_url(earliest)
    assert_select "#opening-balances-link a[href=?]", fiscal_year_opening_balances_path(earliest), text: "期首残高を入力 →"

    get edit_fiscal_year_url(@fiscal_year)
    assert_select "#opening-balances-link a", count: 0
    assert_select "#opening-balances-link p", text: /前年から繰り越されます/

    # A later year's address leads to the earliest year's page, and saves nothing itself.
    get fiscal_year_opening_balances_url(@fiscal_year)
    assert_redirected_to fiscal_year_opening_balances_url(earliest)
    patch fiscal_year_opening_balances_url(@fiscal_year), params: { amounts: amounts("101" => "30000") }
    assert_redirected_to fiscal_year_opening_balances_url(earliest)
    assert_nil book.reload.opening_entry
  end

  test "the page lists every balance-sheet account and shows 元入金 as computed, never as a field" do
    get fiscal_year_opening_balances_url(@fiscal_year)

    assert_select "h1", text: "2099年 期首残高"
    assert_select "p", text: /2099年1月1日時点で/
    labels = css_select("form label").map(&:text)
    assert_equal [ "101 現金", "102 普通預金", "102-1 普通預金（事業用）", "102-2 普通預金（ネット銀行）", "103 売掛金" ], labels.first(5)
    assert_includes labels, "202 未払金"
    assert_not_includes labels, "190 事業主貸"
    assert_not_includes labels, "290 事業主借"
    assert_not_includes labels, "300 元入金"
    assert_select "#opening-capital", text: /元入金.*¥0/m
    assert_select "#opening-capital input", count: 0
  end

  test "saving posts the opening entry and shows the amounts and 元入金 again" do
    patch fiscal_year_opening_balances_url(@fiscal_year), params: { amounts: amounts("102-1" => "1200000", "101" => "30000", "202" => "80000") }

    assert_redirected_to fiscal_year_opening_balances_url(@fiscal_year)
    assert_equal "期首残高を保存しました。", flash[:notice]
    follow_redirect!
    assert_select "input[name=?][value='1200000']", "amounts[#{@bank.account.id}]"
    assert_select "#opening-capital", text: /¥1,150,000/ # 1,200,000 + 30,000 − 80,000

    get balance_sheet_fiscal_year_url(@fiscal_year)
    assert_select "div", text: /元入金（期首）\s*¥1,150,000/
    assert_select "p", text: "資産 = 負債 + 資本 ✓"

    get journal_fiscal_year_url(@fiscal_year)
    assert_select "td[lang=ja]", text: "開始仕訳（期首残高）"
  end

  test "an amount that can't be read saves nothing and comes back as typed" do
    patch fiscal_year_opening_balances_url(@fiscal_year), params: { amounts: amounts("101" => "-5", "103" => "550000") }

    assert_response :unprocessable_entity
    assert_select "#opening-balances-error", text: "金額は0以上の整数（円）で入力してください。"
    assert_select "input[name=?][value='-5']", "amounts[#{book.cash_account.id}]"
    assert_select "input[value='550000']"
    assert_nil book.reload.opening_entry
  end

  test "creating an earlier year moves the opening balances to it and says so" do
    patch fiscal_year_opening_balances_url(@fiscal_year), params: { amounts: amounts("101" => "30000") }

    post fiscal_years_url, params: { fiscal_year: { year: 2098 } }

    assert_equal "期首残高を2098年に移しました。2098年1月1日時点の金額になっているか、設定から確認してください。", flash[:alert]
    assert_equal [ 2098, Date.new(2098, 1, 1) ], book.reload.opening_entry.then { |entry| [ entry.fiscal_year.year, entry.date ] }
  end

  private

  def expense_params(**attributes)
    { description: "文房具", amount: 3_300, category: "other", business_ratio: 100, date: "2099-04-10", purchase_channel: "in_person" }.merge(attributes)
  end

  def revenue_params(**attributes)
    { client_name: "取引先", amount: 110_000, date: "2099-04-30", deposit_account_id: @bank.account.id }.merge(attributes)
  end

  # { account id => text }, as the page's fields are named.
  def amounts(by_code) = by_code.to_h { |code, amount| [ book.accounts.find_by!(code: code).id.to_s, amount ] }

  # A sale registered from an issued 請求書 with the given 支払期限.
  def invoiced_sale(issued_on:, due_on:)
    book.create_business_profile!(name: "山田 太郎")
    client = book.clients.create!(name: "請求先株式会社")
    invoice = book.documents.new(client: client, issued_on: issued_on, due_on: due_on)
    invoice.lines.build(description: "作業", unit_price: 50_000)
    invoice.save!
    invoice.issue!
    invoice.register_revenue!
  end
end
