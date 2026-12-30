# frozen_string_literal: true

require "test_helper"

class FiscalYearsControllerTest < ActionDispatch::IntegrationTest
  setup { sign_in }

  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2099)
    @fiscal_year.revenues.create!(client_name: "テスト社", amount: 5_000_000, date: Date.new(2099, 6, 1))
    @fiscal_year.expenses.create!(description: "PC", amount: 1_000_000, category: :equipment, business_ratio: 100, date: Date.new(2099, 6, 1))
  end

  test "dashboard renders the tax-reserve banner and analysis links" do
    get fiscal_year_url(@fiscal_year)
    assert_response :success
    assert_match "納税準備の目安", @response.body
    assert_match "節税シミュレーション", @response.body
  end

  test "the tax summary shows tax withheld by clients on its own line, only when there is some" do
    get tax_summary_fiscal_year_url(@fiscal_year)
    assert_match "源泉徴収税額 給与", @response.body
    assert_no_match "源泉徴収税額 売上", @response.body

    @fiscal_year.revenues.sole.update!(withholding_tax: 100_000)
    get tax_summary_fiscal_year_url(@fiscal_year)
    assert_match "源泉徴収税額 売上", @response.body
    assert_match "-¥100,000", @response.body
  end

  test "cashflow page renders the SVG chart and breakdowns" do
    get cashflow_fiscal_year_url(@fiscal_year)
    assert_response :success
    assert_match "月次キャッシュフロー", @response.body
    assert_match "<svg", @response.body
    assert_match "取引先別", @response.body
  end

  test "tax-reserve page renders the breakdown" do
    get tax_reserve_fiscal_year_url(@fiscal_year)
    assert_response :success
    assert_match "納税準備の目安", @response.body
    assert_match "国民健康保険", @response.body
  end

  test "tax-saving page renders the marginal rate and instruments" do
    get tax_saving_fiscal_year_url(@fiscal_year)
    assert_response :success
    assert_match "限界税率", @response.body
    assert_match "小規模企業共済", @response.body
  end

  # --- the year's settings

  test "the settings are saved, and the 青色申告特別控除 and 消費税 follow them" do
    year = book.fiscal_years.create!(year: 2026)
    year.revenues.create!(client_name: "テスト社", amount: 1_100_000, date: Date.new(2026, 6, 1))

    patch fiscal_year_url(year), params: { fiscal_year: { blue_return: "true", bookkeeping: "double_entry", submission: "paper",
                                                          consumption_tax_method: "simplified", simplified_business_class: "2" } }
    assert_redirected_to fiscal_year_url(year)

    year.reload
    assert_equal 550_000, year.blue_deduction_limit
    assert_equal 20_000, year.consumption_tax_payable # 100,000 × (1 − 80%), 第二種事業
    follow_redirect!
    assert_select "span", text: "青色申告（控除 ¥550,000）"
    assert_select "#consumption-tax-unset", count: 0
  end

  test "the form offers only the 消費税 methods the year allows, and says what the settings give" do
    get edit_fiscal_year_url(book.fiscal_years.create!(year: 2026))
    assert_select "input[type=radio][name='fiscal_year[consumption_tax_method]']", count: 4
    assert_select "input[value='twenty_percent']"
    assert_select "#blue-deduction", text: "この年の設定では、青色申告特別控除は最大¥650,000です。"
    assert_select "p", text: /この年はまだ選ばれていません/

    get edit_fiscal_year_url(book.fiscal_years.create!(year: 2027))
    assert_select "input[value='twenty_percent']", count: 0
    assert_select "input[value='thirty_percent']"
    assert_select "#blue-deduction", text: /最大¥650,000です。 この年から設けられた、優良な電子帳簿/
  end

  test "a year that has records isn't deleted, and the list says why" do
    assert_no_difference -> { FiscalYear.count } do
      delete fiscal_year_url(@fiscal_year)
    end
    assert_redirected_to fiscal_years_url
    follow_redirect!
    assert_select "p", text: "経費・売上・手動仕訳のある年度は削除できません。帳簿は保存しておく必要があります。"

    empty = book.fiscal_years.create!(year: 2098)
    assert_difference -> { FiscalYear.count }, -1 do
      delete fiscal_year_url(empty)
    end
    follow_redirect!
    assert_select "p", text: "確定申告年度を削除しました。"
  end

  test "no page offers to delete a year" do
    [ fiscal_years_url, fiscal_year_url(@fiscal_year), edit_fiscal_year_url(@fiscal_year) ].each do |page|
      get page
      assert_select "form[action='#{fiscal_year_path(@fiscal_year)}'] input[name=_method][value=delete]", count: 0
    end
  end

  test "a method the year doesn't allow is refused on the form" do
    year = book.fiscal_years.create!(year: 2027)
    patch fiscal_year_url(year), params: { fiscal_year: { consumption_tax_method: "twenty_percent" } }

    assert_response :unprocessable_entity
    assert_select "p", text: "この年には選べない方式です"
    assert year.reload.consumption_tax_unset?
  end

  test "starting a year copies the latest year's settings; the 2割特例 into 2027 becomes unset, and the dashboard asks" do
    @fiscal_year.expenses.destroy_all
    @fiscal_year.revenues.destroy_all
    @fiscal_year.destroy! # so 2026 is the latest
    latest = book.fiscal_years.create!(year: 2026, bookkeeping: :simplified, consumption_tax_timing: :when_paid,
                                       consumption_tax_method: :twenty_percent)

    travel_to Date.new(2027, 1, 5) do
      get fiscal_year_url(latest)
      assert_select "button", text: "2027年の帳簿を始める"

      post fiscal_years_url, params: { fiscal_year: { year: 2027 } }
      started = book.fiscal_years.find_by!(year: 2027)
      assert_redirected_to fiscal_year_url(started)

      assert started.bookkeeping_simplified?
      assert started.consumption_tax_when_paid?
      assert started.consumption_tax_unset?

      started.revenues.create!(client_name: "テスト社", amount: 1_100_000, date: Date.new(2027, 1, 5))
      follow_redirect!
      assert_select "#consumption-tax-unset", text: /この年の消費税の申告方法はまだ設定されていません。いまは、この年に使える方式のうち最も低い額になる3割特例で計算しています。/ do
        assert_select "a[href='#{edit_fiscal_year_path(started)}']", text: "年度の設定で選ぶ"
      end
    end
  end

  test "a 白色申告 year has no special deduction" do
    year = book.fiscal_years.create!(year: 2026, blue_return: false)

    assert_equal 0, year.blue_deduction_limit
    get edit_fiscal_year_url(year)
    assert_select "#blue-deduction", text: "白色申告には青色申告特別控除はありません。"
  end

  test "the dashboard's reserve says when it uses rules not yet settled for its year" do
    year = book.fiscal_years.create!(year: 2026)
    year.revenues.create!(client_name: "テスト社", amount: 1_100_000, date: Date.new(2026, 6, 1))

    get fiscal_year_url(year)
    assert_select "#reserve-estimated", text: "まだ決まっていない税制を含む見込みです" # 令和9年度's 住民税 and 国保

    get tax_reserve_fiscal_year_url(year)
    assert_select "#estimated-rules", text: /住民税: 2026年度、国民健康保険: 2026年度/

    past = book.fiscal_years.create!(year: 2024)
    past.revenues.create!(client_name: "テスト社", amount: 1_100_000, date: Date.new(2024, 6, 1))
    get fiscal_year_url(past)
    assert_select "#reserve-estimated", count: 0
    get tax_reserve_fiscal_year_url(past)
    assert_select "#estimated-rules", count: 0
  end

  test "the deductions page shows the year's 基礎控除" do
    get fiscal_year_deductions_url(book.fiscal_years.create!(year: 2026))
    assert_match "¥1,040,000", response.body # 合計所得 of 0 is within the first tier

    get fiscal_year_deductions_url(book.fiscal_years.create!(year: 2024))
    assert_match "¥480,000", response.body
  end
end
