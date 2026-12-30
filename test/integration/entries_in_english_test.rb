# frozen_string_literal: true

require "test_helper"

# 経費, 定期経費 and 売上 as someone who reads English sees them: the pages, the
# messages after saving and the reasons something wasn't saved. What they
# typed, and what gets stored, stays as it is.
class EntriesInEnglishTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Date.new(2030, 6, 3)
    user.update!(locale: "en")
    sign_in
    @fiscal_year = book.fiscal_years.create!(year: 2030, blue_return: false)
  end

  teardown { travel_back }

  test "the expense list" do
    @fiscal_year.expenses.create!(description: "技術書", amount: 3_300, category: :books, date: Date.new(2030, 5, 10), invoice_eligible: false)
    @fiscal_year.expenses.create!(description: "MacBook Pro", amount: 150_000, category: :equipment, date: Date.new(2030, 5, 20), purchase_channel: :online)

    get fiscal_year_expenses_url(@fiscal_year)

    assert_select "html[lang=en]"
    assert_select "h1", text: "Expenses"
    assert_select "a", text: "＋ Add an expense"
    assert_equal [ "Date", "Description", "Category", "Amount", "" ], css_select("thead th").map { |th| th.text.strip }
    assert_select "tbody tr", text: /技術書/ do
      assert_select "span", text: "(No qualified invoice (インボイス))"
      assert_select "span", text: "(Receipt needed)"
      assert_select "td", text: "Books & learning (新聞図書費)"
      assert_select "button[data-turbo-confirm=?]", "Delete “技術書” (¥3,300)?", text: "Delete"
    end
    assert_select "tbody tr", text: /MacBook Pro/ do
      assert_select "span", text: "(¥100,000 or more: an asset?)"
      assert_select "span", text: "(Online)"
    end
    assert_select "tfoot td", text: "Total"
  end

  test "the expense list's filters" do
    @fiscal_year.expenses.create!(description: "技術書", amount: 3_300, category: :books, date: Date.new(2030, 5, 10))
    @fiscal_year.expenses.create!(description: "ノート", amount: 300, category: :other, date: Date.new(2030, 5, 11))

    get fiscal_year_expenses_url(@fiscal_year, q: "技術", amount_min: "1000")

    assert_select "input[name=q][placeholder=?]", "Search descriptions and payees (支払先)"
    assert_select "input[name=date_from][aria-label=?]", "From date"
    assert_select "input[name=date_to][aria-label=?]", "To date"

    get fiscal_year_expenses_url(@fiscal_year, date_from: "2030-05-01")
    assert_select "select[name=month][disabled] option", text: "Month: a date range is set"

    get fiscal_year_expenses_url(@fiscal_year, q: "技術", amount_min: "1000")
    assert_select "select[name=month] option", text: "Month: all"
    assert_select "select[name=category] option", text: "Category: all"
    assert_select "select[name=payment_account_id][aria-label=?]", "Paid from (支払元)" do
      assert_select "option", text: "Paid from (支払元): all"
      assert_select "option[value=none]", text: "Ordinary deposits (普通預金), no particular account" # as the form says it
    end
    assert_select "select[name=needs] option", text: "Needs attention: all"
    assert_select "select[name=needs] option[value=receipt]", text: "Receipt needed"
    assert_select "button[type=submit]", text: "Filter"
    assert_select "details[open] summary", text: "More filters"
    assert_select "#filter-summary", text: /1 expense matches/
    assert_select "#filter-summary a", text: "Clear filters"
    assert_select "tfoot td", text: "Total of the filtered list"

    get fiscal_year_expenses_url(@fiscal_year, month: "5")
    assert_select "#filter-summary", text: /2 expenses match/

    get fiscal_year_expenses_url(@fiscal_year, month: "1")
    assert_select "#no-matches", text: /No expenses match these filters\./

    book.bank_accounts.create!(label: "Business", bank_name: "サンプル銀行", number: "1234567") # the form's blank choice goes
    get fiscal_year_expenses_url(@fiscal_year)
    assert_select "option[value=none]", text: "Nothing recorded under Paid from (支払元)"
  end

  test "the expense form names official terms with their original" do
    get new_fiscal_year_expense_url(@fiscal_year)

    assert_select "h1", text: "Add an expense"
    assert_select "label", text: "Amount, tax included"
    assert_select "label", text: "Payee (支払先)"
    assert_select "p", text: "The name of the shop or company"
    assert_select "label", text: "Business-use ratio (家事按分率)"
    assert_select "label span[lang=ja]", text: "家事按分率"
    assert_select "label", text: "Qualified invoice (インボイス)"
    assert_select "label", text: "Useful life (耐用年数)"
    assert_select "select[name='expense[invoice_eligible]'] option", text: "Yes, with a qualified invoice (適格請求書)"
    assert_select "select[name='expense[accounting_method]'] option", text: "Automatic (decided from the amount)"
    assert_select "input[type=submit][value=Record]"
    assert_select "a", text: "Cancel"
  end

  test "saving an expense, and why one wasn't saved" do
    post fiscal_year_expenses_url(@fiscal_year), params: { expense: { description: "", amount: 150_000, category: "equipment", kind: "asset",
                                                                      accounting_method: "small_asset_special", business_ratio: 100, date: "2030-05-20" } }
    assert_response :unprocessable_entity
    assert_select "p.text-negative", text: "Please fill this in"
    assert_select "p.text-negative", text: "The special measure for small depreciable assets (少額減価償却資産の特例) is only available with a blue return (青色申告)"

    post fiscal_year_expenses_url(@fiscal_year), params: { expense: { description: "文房具", amount: 1_100, category: "other", business_ratio: 100, date: "2030-05-20" } }
    assert_equal "The expense has been recorded.", flash[:notice]

    delete fiscal_year_expense_url(@fiscal_year, @fiscal_year.expenses.sole)
    follow_redirect!
    assert_includes response.body, "The expense has been deleted."
    assert_select "p", text: "No expenses have been recorded yet."
  end

  test "the 定期経費 list and form" do
    get recurring_expenses_url
    assert_select "h1", text: "Recurring expenses"
    assert_select "p", text: /such as rent, communication expenses \(通信費\) and utilities/

    rent = book.recurring_expenses.create!(description: "家賃", amount: 120_000, category: :office, business_ratio: 30, starts_on: Date.new(2030, 5, 27),
                                           skipped_months: [ "2030-05-01" ])
    book.recurring_expenses.create!(description: "電気", category: :utilities, starts_on: Date.new(2030, 1, 31), ends_on: Date.new(2030, 3, 31))

    get recurring_expenses_url
    assert_equal [ "Description", "Category", "Amount", "Business use", "Payment day", "Period", "" ], css_select("thead th").map { |th| th.text.strip }
    assert_select "tbody tr", text: /家賃/ do
      assert_select "td", text: "Rent & office (地代家賃)"
      assert_select "td", text: "Monthly on day 27"
      assert_select "td", text: "From May 2030"
      assert_select "button[data-turbo-confirm=?]", "Delete the recurring expense “家賃”? Expenses already recorded will stay."
    end
    assert_select "tbody tr", text: /電気/ do
      assert_select "td", text: /Ended/
      assert_select "td", text: "Entered each time"
      assert_select "td", text: "Monthly on the last day"
    end

    get edit_recurring_expense_url(rent)
    assert_select "h1", text: "Edit recurring expense"
    assert_select "label", text: "Repeats"
    assert_select "label", text: "First payment"
    assert_select "legend", text: "Skipped months"
    assert_select "fieldset label", text: "May 2030"
    assert_select "input[type=submit][value=Update]"

    patch recurring_expense_url(rent), params: { recurring_expense: { description: "", ends_on: "2030-01-01" } }
    assert_response :unprocessable_entity
    assert_select "p.text-negative", text: "Please enter a description"
    assert_select "p.text-negative", text: "The end date must be after the first payment"
  end

  test "recording a bill says so in English, and the expense keeps the description it was given" do
    power = book.recurring_expenses.create!(description: "電気", category: :utilities, starts_on: Date.new(2030, 6, 26))
    rent = book.recurring_expenses.create!(description: "家賃", amount: 120_000, category: :office, starts_on: Date.new(2030, 5, 27))

    post record_recurring_expense_url(power), params: { month: "2030-06-01", amount: "8200" }
    assert_equal "電気 (June) has been recorded as an expense.", flash[:notice]
    assert_equal "電気", @fiscal_year.expenses.sole.description

    post record_recurring_expense_url(power), params: { month: "2030-07-01", amount: "" }
    assert_equal "電気 (July) couldn't be recorded: Please enter an amount of ¥1 or more", flash[:alert]

    post skip_recurring_expense_url(rent), params: { month: "2030-05-01" }
    assert_equal "家賃 (May) has been skipped. You can bring it back by editing the recurring expense.", flash[:notice]

    post record_all_recurring_expenses_url, params: { fiscal_year_id: @fiscal_year.id }
    assert_equal "Recorded 1 recurring expense.", flash[:notice]
  end

  test "the sales list, its inline copy and the form" do
    revenue = @fiscal_year.revenues.create!(client_name: "株式会社テックコープ", amount: 550_000, withholding_tax: 51_050, date: Date.new(2030, 4, 30))

    get fiscal_year_revenues_url(@fiscal_year)
    assert_select "h1", text: "Business revenue (事業収入)"
    assert_select "h1 span[lang=ja]", text: "事業収入"
    assert_select "a", text: "＋ Add a sale"
    assert_equal [ "Date", "Client", "Amount (tax included)", "Consumption tax (消費税)", "Payment received (入金)", "" ], css_select("thead th").map { |th| th.text.strip }
    assert_select "td p", text: "Withholding (源泉徴収) ¥51,050"
    assert_select "a[title=?]", "Duplicate for next month", text: "Duplicate"
    assert_select "button[data-turbo-confirm=?]", "Delete the sale to “株式会社テックコープ” (¥550,000)?", text: "Delete"

    get new_fiscal_year_revenue_url(@fiscal_year, from_revenue: revenue.id), headers: { "Turbo-Frame" => Views::Revenues::CopyRow.frame_id(revenue) }
    assert_select "turbo-frame form" do
      assert_select "label", text: "Amount (tax included)"
      assert_select "label", text: "Withholding (源泉徴収)"
      assert_select "input[type=submit][value=Record]"
      assert_select "button", text: "Cancel"
    end

    get new_fiscal_year_revenue_url(@fiscal_year)
    assert_select "h1", text: "Add a sale"
    assert_select "label", text: "Client name"
    assert_select "label", text: "Tax withheld (源泉徴収税額)"
    assert_select "p", text: /final tax return \(確定申告\)/

    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: { client_name: "A社", amount: 1_000, withholding_tax: 2_000, date: "2030-05-01" } }
    assert_response :unprocessable_entity
    assert_select "p.text-negative", text: "The tax withheld (源泉徴収税額) can't be more than the amount"

    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: { client_name: "A社", amount: 1_000, date: "2030-05-01" } }
    assert_equal "The sale has been recorded.", flash[:notice]
  end
end
