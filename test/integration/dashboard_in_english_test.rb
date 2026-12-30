# frozen_string_literal: true

require "test_helper"

# The year dashboard, the list of years and a year's settings for someone who
# reads English: every section that only appears in some state of the books,
# with official terms as "Translation (原語)" and dates in English order.
class DashboardInEnglishTest < ActionDispatch::IntegrationTest
  setup do
    user.update!(locale: "en")
    sign_in
  end

  test "the year's summary, with its terms followed by their originals" do
    travel_to Date.new(2031, 6, 10) do
      fiscal_year = book.fiscal_years.create!(year: 2031, business_profit_target: 300_000)
      fiscal_year.revenues.create!(client_name: "取引先", amount: 100_000, date: Date.new(2031, 4, 30))
      fiscal_year.expenses.create!(description: "家賃", amount: 40_000, category: :office, business_ratio: 50, date: Date.new(2031, 6, 5))

      get fiscal_year_url(fiscal_year)

      assert_select "html[lang=en]"
      assert_select "h1", text: "2031"
      assert_select "#business-profit h2", text: "Business profit"
      assert_select "#business-profit", text: /Sales − expenses after business-use apportionment \(家事按分\) · before the blue-return special deduction \(青色申告特別控除\)/
      assert_select "#business-profit span[lang=ja]", text: "青色申告特別控除"
      assert_select "#business-profit-target", text: /Target\s*¥300,000/
      assert_select "#business-profit-target [role=meter][aria-label='Progress towards the business profit target']"
      assert_select "#business-profit-target", text: /Still to go\s*¥220,000/
      assert_select "#year-summary", text: /Sales\s*¥100,000\s*1 entry/
      assert_select "#expense-totals", text: /Expenses\s*¥20,000\s*After business-use apportionment \(家事按分\) · 1 entry\s*This month: ¥40,000/
      assert_select "#year-summary a", text: /About [\d.]+% of sales · Breakdown →/
      assert_select "#year-summary a", text: "Cash flow →"
      assert_select "p", text: "Salary income (給与所得)"
      assert_select "p", text: "Income deductions (所得控除)"
      assert_select "p", text: "Not entered · basic deduction (基礎控除) calculated automatically"
    end
  end

  test "a reached target, a salary and deductions" do
    fiscal_year = book.fiscal_years.create!(year: 2099, blue_return: false, business_profit_target: 50_000)
    fiscal_year.revenues.create!(client_name: "取引先", amount: 80_000, date: Date.new(2099, 1, 31))
    fiscal_year.create_salary_income!(gross_salary: 3_000_000, tax_withheld: 0, social_insurance: 0)
    fiscal_year.deductions.create!(deduction_type: :kokumin_pension, amount: 200_000)

    get fiscal_year_url(fiscal_year)

    assert_select "#business-profit-target", text: /✓ Target reached\s*\+¥30,000/
    assert_select "#business-profit", text: /before the blue-return/, count: 0 # a white return has no such deduction
    assert_select "p", text: /Gross salary \(支払金額\) ¥3,000,000/
    assert_select "p", text: "1 entry · basic deduction (基礎控除) calculated automatically"
  end

  test "catching up: how far entry has got, months without sales and receipts to attach" do
    travel_to Date.new(2031, 6, 10) do
      fiscal_year = book.fiscal_years.create!(year: 2031)

      get fiscal_year_url(fiscal_year)
      assert_select "#catch-up h2", text: "Catch up"
      assert_select "#catch-up", text: /Nothing entered yet/
      assert_select "#catch-up", text: /Nothing needs your attention ✓/
      assert_select "p", text: "No expenses yet. Add one with the row above."
      assert_select "p", text: "No sales yet."
      assert_select "#year-summary", text: /Recommended tax reserve\s*—\s*Calculated once you enter income/

      fiscal_year.revenues.create!(client_name: "取引先", amount: 100_000, date: Date.new(2031, 2, 28))
      fiscal_year.revenues.create!(client_name: "取引先", amount: 100_000, date: Date.new(2031, 4, 30))
      fiscal_year.expenses.create!(description: "文房具", amount: 1_000, category: :other, date: Date.new(2031, 5, 2))

      get fiscal_year_url(fiscal_year)
      assert_select "#catch-up", text: /Entered: expenses to May 2 · sales to Apr 30/
      assert_select "#catch-up li", text: /Months with no sales entered:\s*Mar, May/
      assert_select "#catch-up li a", text: "Add a sale →"
      assert_select "#catch-up li", text: /Expenses with no receipt attached:\s*1\s*Check in the expense list →/
      assert_select "#recent-expenses li:not(:has(a))", text: /May\s*Spent ¥1,000/
      assert_select "#recent-expenses a", text: /May 2\s*文房具\s*¥1,000/
      assert_select "#recent-revenues a[title='Duplicate for next month']", text: "Duplicate"
    end
  end

  test "recurring bills waiting to be recorded, and none" do
    travel_to Date.new(2031, 6, 3) do
      fiscal_year = book.fiscal_years.create!(year: 2031)
      rent = book.recurring_expenses.create!(description: "家賃", amount: 120_000, category: :office, business_ratio: 30, starts_on: Date.new(2031, 5, 27))

      get fiscal_year_url(fiscal_year)
      assert_select "#recurring-bills h3", text: "Recurring expenses: 2 bills to record"
      assert_select "#recurring-bills a", text: "Manage →"
      assert_select "#recurring-bills li", text: /May 27\s*家賃\s*30% business use/ do
        assert_select "label", text: "Amount of 家賃 for May"
        assert_select "input[name=amount][placeholder=Amount]"
        assert_select "button", text: "Record"
        assert_select "button[data-turbo-confirm='Skip 家賃 for May?']", text: "Skip"
      end
      assert_select "#recurring-bills button", text: "Record all 2 fixed-amount bills"

      rent.skip!(Date.new(2031, 5, 1))
      get fiscal_year_url(fiscal_year)
      assert_select "#recurring-bills h3", text: "Recurring expenses: 1 bill to record"

      rent.skip!(Date.new(2031, 6, 1))
      get fiscal_year_url(fiscal_year)
      assert_select "#recurring-bills", text: /Recurring expenses: nothing left to record ✓\s+Manage/
    end
  end

  test "the open filing and the year not started yet" do
    travel_to Date.new(2031, 2, 1) do
      previous = book.fiscal_years.create!(year: 2030)
      previous.revenues.create!(client_name: "取引先", amount: 100_000, date: Date.new(2030, 12, 25))

      get fiscal_year_url(previous)
      assert_select "a[href='#{tax_summary_fiscal_year_path(previous)}']", text: /Final tax return \(確定申告\) for 2030/ do
        assert_select "p", text: "Due: Income tax (所得税) by Mar 17, Consumption tax (消費税) by Mar 31" # the 15th is a Saturday
        assert_select "span", text: "Tax calculation →"
      end
      assert_select "p", text: "There are no records for 2031 yet"
      assert_select "p", text: "It will be created with last year's settings for the return (Blue return (青色申告), ¥650,000 deduction) and for consumption tax (消費税)."
      assert_select "button", text: "Start the 2031 books"

      post fiscal_years_url, params: { fiscal_year: { year: 2031 } }
      follow_redirect!
      assert_select "p", text: "The year has been created."
      assert_select "p", text: /No sales yet\. You can duplicate a monthly sale from the 2030 list\./ do
        assert_select "a[href='#{fiscal_year_revenues_path(previous)}']", text: "the 2030 list"
      end
    end
  end

  test "the list of years and a year's settings" do
    get fiscal_years_url
    assert_select "h1", text: "Years"
    assert_select "p", text: "No years have been started yet."
    assert_select "a", text: "Create your first year"

    get new_fiscal_year_url
    assert_select "h1", text: "Start a year"
    assert_select "legend", text: "Tax return"
    assert_select "label", text: /Blue return \(青色申告\)\s*If you are approved to file a blue return/
    assert_select "label", text: /Double-entry bookkeeping \(複式簿記\)\s*The books this app keeps/
    assert_select "label", text: /On paper\s*Filed on paper/
    assert_select "#blue-deduction", text: /the Blue-return special deduction \(青色申告特別控除\) is up to ¥650,000/
    assert_select "legend", text: "Consumption tax (消費税): how it is settled"
    assert_select "label", text: /Standard method \(本則課税\)\s*The tax on purchases is taken off the tax on sales/
    assert_select "label", text: "Business category (事業区分)"
    assert_select "option", text: "Category 5 business (第五種事業): services and the like, Deemed purchase rate (みなし仕入率) 50%"
    assert_select "label", text: "When consumption tax (消費税) is deducted as an expense"
    assert_select "p", text: /Under tax-inclusive accounting \(税込経理方式\).*taxes and dues \(租税公課\)/
    assert_select "label", text: "Business profit target"
    assert_select "input[placeholder='e.g. 2025']"
    assert_select "input[type=submit][value=Create]"

    travel_to Date.new(2031, 6, 10) do
      fiscal_year = book.fiscal_years.create!(year: 2031)
      fiscal_year.revenues.create!(client_name: "取引先", amount: 100_000, date: Date.new(2031, 4, 30))

      get fiscal_years_url
      assert_select "h3", text: "2031"
      assert_select "a[href='#{fiscal_year_path(fiscal_year)}']", text: /This year\s*Sales: ¥100,000\s*Expenses: ¥0/

      get edit_fiscal_year_url(fiscal_year)
      assert_select "h1", text: "2031 Settings"
      assert_select "input[type=submit][value=Update]"

      patch fiscal_year_url(fiscal_year), params: { fiscal_year: { business_profit_target: 300_000 } }
      follow_redirect!
      assert_select "p", text: "The year has been updated."

      delete fiscal_year_url(fiscal_year)
      follow_redirect!
      assert_select "p", text: "A year that has expenses, sales or manual journal entries can't be deleted. Its books have to be kept."

      delete fiscal_year_url(book.fiscal_years.create!(year: 2040))
      follow_redirect!
      assert_select "p", text: "The year has been deleted."
    end
  end
end
