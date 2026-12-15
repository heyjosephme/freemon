# frozen_string_literal: true

require "test_helper"

# 支払元, 入金 and 期首残高 as someone reading English sees them: the official
# terms with their originals, everything else plainly translated.
class MoneyAccountsInEnglishTest < ActionDispatch::IntegrationTest
  setup do
    user.update!(locale: "en")
    sign_in
    @fiscal_year = book.fiscal_years.create!(year: 2030)
    @bank = book.bank_accounts.create!(label: "Business", bank_name: "サンプル銀行", number: "1234567")
  end

  test "the expense form's 支払元" do
    get new_fiscal_year_expense_url(@fiscal_year)

    assert_select "label[for=expense_payment_account_id]", text: "Paid from (支払元)"
    assert_equal [ "Business account (Business)", "Personal money or card" ], css_select("#expense_payment_account_id option").map(&:text)
    assert_select "p", text: /choose “Personal money or card”, which is booked as owner's contributions \(事業主借\)/

    book.update!(cash_managed: true)
    get new_fiscal_year_expense_url(@fiscal_year)
    assert_equal [ "Business account (Business)", "Business cash (register or safe)", "Personal money or card" ],
                 css_select("#expense_payment_account_id option").map(&:text)

    get new_recurring_expense_url
    assert_select "#recurring_expense_payment_account_id option", text: "Default bank account (whichever it is when a bill is recorded)"
  end

  test "a sale's 入金, in the form, the list and the dashboard" do
    get new_fiscal_year_revenue_url(@fiscal_year)
    assert_select "#receipt-fields legend", text: "Payment received (入金)"
    assert_select "label", text: "Already received"
    assert_select "p", text: "Untick it and the sale stays in Accounts receivable (売掛金) until it is paid."
    assert_select "label", text: "Date received"
    assert_select "label", text: "Received into"

    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: { client_name: "Acme", amount: 110_000, date: "2030-04-30", marked_received: "1", received_on: "2030-04-01" } }
    assert_select "p.text-negative", text: "The date received can't be before the date of the sale."

    unpaid = @fiscal_year.revenues.create!(client_name: "Acme", amount: 110_000, date: Date.new(2030, 4, 30))
    get fiscal_year_revenues_url(@fiscal_year)
    assert_select "td span", text: "Unpaid"
    assert_select "td button", text: "Mark as received"
    assert_select "tfoot td", text: "Unpaid ¥110,000"

    get fiscal_year_url(@fiscal_year)
    assert_select "#unreceived-sales h3", text: "1 sale not yet received"

    travel_to(Date.new(2030, 6, 3)) { post receive_fiscal_year_revenue_url(@fiscal_year, unpaid) }
    assert_equal "The sale to “Acme” has been recorded as received on Jun 3.", flash[:notice]
  end

  test "the note for sales entered before 入金" do
    book.update!(received_notice: true)

    get fiscal_year_url(@fiscal_year)

    assert_select "#received-notice p", text: "Earlier sales have been recorded as received on the day of the sale"
    assert_select "#received-notice p", text: /counts as received on its own date, into Ordinary deposits \(普通預金\)/
    assert_select "#received-notice button", text: "Dismiss"
  end

  test "期首残高" do
    get edit_fiscal_year_url(@fiscal_year)
    assert_select "#opening-balances-link h3", text: "Opening balance (期首残高)"
    assert_select "#opening-balances-link a", text: "Enter opening balances (期首残高) →"

    get fiscal_year_opening_balances_url(@fiscal_year)
    assert_select "h1", text: "2030 Opening balance (期首残高)"
    assert_select "p", text: "Saving posts them to the journal (仕訳帳) as the Opening entry (開始仕訳) of that day."
    assert_select "label", text: "102 Ordinary deposits (普通預金)"
    assert_select "label", text: "101 Cash (現金)", count: 0 # the book doesn't manage cash
    assert_select "label", text: "102-1 普通預金（Business）" # a bank account's journal account, as it is stored
    assert_select "#opening-capital p", text: "Owner's capital (元入金)"

    patch fiscal_year_opening_balances_url(@fiscal_year), params: { amounts: { book.accounts.find_by!(code: "102").id => "abc" } }
    assert_select "#opening-balances-error", text: "Enter each amount as a whole number of yen, 0 or more."

    patch fiscal_year_opening_balances_url(@fiscal_year), params: { amounts: { book.accounts.find_by!(code: "102").id => "30000" } }
    assert_equal "The opening balances (期首残高) have been saved.", flash[:notice]

    post fiscal_years_url, params: { fiscal_year: { year: 2029 } }
    assert_equal "The opening balances (期首残高) have moved to 2029. Check in the year's settings that they are the amounts as of January 1st, 2029.", flash[:alert]
  end

  test "現金を管理する on the book's settings page" do
    get business_profile_url
    assert_select "form#cash-setting label", text: /Manage cash\s*Turn this on if the business takes or keeps cash in a register or a safe/

    patch cash_business_profile_url, params: { book: { cash_managed: "1" } }
    assert_equal "The book now manages cash.", flash[:notice]
    patch cash_business_profile_url, params: { book: { cash_managed: "0" } }
    assert_equal "The book no longer manages cash.", flash[:notice]
  end
end
