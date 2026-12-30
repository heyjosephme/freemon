# frozen_string_literal: true

require "test_helper"

# 支払先 on the expense and 定期経費 forms: saved as typed (trimmed), suggested
# from what this book has used, and never from another book.
class ExpensePayeeTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Date.new(2030, 6, 3)
    sign_in
    @year = book.fiscal_years.create!(year: 2030)
    @year.expenses.create!(description: "技術書", amount: 3_520, date: Date.new(2030, 5, 10), payee: "ほしぞら書房")
    @year.expenses.create!(description: "回線", amount: 6_000, date: Date.new(2030, 5, 27), payee: "つばめ光ネット")
    theirs = create_book
    theirs.fiscal_years.create!(year: 2030).expenses.create!(description: "よその経費", amount: 999, date: Date.new(2030, 6, 1), payee: "よその店")
  end

  teardown { travel_back }

  test "the expense form has 支払先 after 内容, with a hint and this book's payees to choose from" do
    get new_fiscal_year_expense_url(@year)

    names = css_select("form input[type=text], form input[type=number], form input[type=date]").map { |input| input["name"] }
    assert_equal %w[expense[description] expense[payee]], names.first(2)
    assert_select "label[for=expense_payee]", text: "支払先"
    assert_select "input[name='expense[payee]'][list=payee-suggestions][maxlength='100']"
    assert_select "p", text: "お店や会社の名前"
    assert_equal %w[つばめ光ネット ほしぞら書房], css_select("datalist#payee-suggestions option").map { |option| option["value"] }
    assert_no_match "よその店", response.body
  end

  test "a 支払先 is saved trimmed, blank is none, and too long is refused with a reason" do
    post fiscal_year_expenses_url(@year), params: { expense: { description: "雑誌", amount: 900, date: "2030-06-01", payee: " 　ほしぞら書房 " } }
    assert_redirected_to fiscal_year_expenses_path(@year)
    expense = @year.expenses.find_by!(description: "雑誌")
    assert_equal "ほしぞら書房", expense.payee

    patch fiscal_year_expense_url(@year, expense), params: { expense: { payee: "　" } }
    assert_nil expense.reload.payee

    patch fiscal_year_expense_url(@year, expense), params: { expense: { payee: "あ" * 101 } }
    assert_response :unprocessable_entity
    assert_select "p.text-negative", text: "100文字以内で入力してください"

    get edit_fiscal_year_expense_url(@year, @year.expenses.find_by!(description: "技術書"))
    assert_select "input[name='expense[payee]'][value='ほしぞら書房']"
  end

  test "the dashboard's quick-add row has no 支払先" do
    get fiscal_year_url(@year)

    assert_select "#quick-add-expense input[name='expense[description]']"
    assert_select "#quick-add-expense input[name='expense[payee]']", count: 0
  end

  test "a 定期経費 has the same field, and the bills it records carry its 支払先" do
    get new_recurring_expense_url
    assert_select "label[for=recurring_expense_payee]", text: "支払先"
    assert_select "input[name='recurring_expense[payee]'][list=payee-suggestions]"
    assert_select "p", text: "お店や会社の名前"
    assert_equal %w[つばめ光ネット ほしぞら書房], css_select("datalist#payee-suggestions option").map { |option| option["value"] }
    assert_no_match "よその店", response.body

    post recurring_expenses_url, params: { recurring_expense: { description: "家賃", payee: " 青葉不動産管理　", amount: 120_000, category: "office",
                                                                business_ratio: 30, interval_months: 1, starts_on: "2030-05-27" } }
    rent = book.recurring_expenses.find_by!(description: "家賃")
    assert_equal "青葉不動産管理", rent.payee

    post record_recurring_expense_url(rent), params: { month: "2030-05-01" }
    assert_equal "青葉不動産管理", @year.expenses.find_by!(recurring_expense: rent).payee

    get fiscal_year_expenses_url(@year)
    assert_select "tbody td:nth-child(2)", text: /家賃\(定期\).*青葉不動産管理/m
  end

  test "定期経費にする carries the expense's 支払先 into the new template" do
    get new_recurring_expense_url(from_expense: @year.expenses.find_by!(description: "回線").id)

    assert_select "input[name='recurring_expense[payee]'][value='つばめ光ネット']"
  end
end
