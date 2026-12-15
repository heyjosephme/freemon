# frozen_string_literal: true

require "test_helper"

# 申告 in English: salary, deductions and the tax pages. Nearly every label
# there is an official term, so it reads "Translation (原語)", with the
# original marked as Japanese; in Japanese the same pages show the original alone.
class FilingInEnglishTest < ActionDispatch::IntegrationTest
  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2026)
    @fiscal_year.create_salary_income!(gross_salary: 3_000_000, tax_withheld: 75_000, social_insurance: 420_000)
    @fiscal_year.revenues.create!(client_name: "クライアントA", amount: 5_500_000, date: Date.new(2026, 4, 1))
    @deduction = @fiscal_year.deductions.create!(deduction_type: :kokumin_pension, amount: 199_320)
    sign_in
  end

  test "the tax calculation names each official term with its original" do
    user.update!(locale: "en")
    get tax_summary_fiscal_year_url(@fiscal_year)

    assert_select "h1", text: "2026 Tax calculation results"
    assert_select "h2", text: "Income tax (所得税): final result"
    assert_select "h2 span[lang=ja]", text: "所得税"
    assert_select "p", text: /\ATo pay: ¥[\d,]+\z/
    assert_select "p", text: "Amount to pay", count: 0 # the old gloss under the headline

    assert_select "h3", text: "Business income (事業所得)"
    assert_select "span", text: "Blue-return special deduction (青色申告特別控除)"
    assert_select "span", text: "Social insurance deduction (社会保険料控除), from salary"
    assert_select "span", text: "Taxable income (課税所得)"
    assert_select "span span[lang=ja]", text: "課税所得"
    assert_select "span", text: "Special reconstruction income tax (復興特別所得税), 2.1%"
    assert_select "span", text: "Tax withheld (源泉徴収税額), from salary"
    assert_select "span", text: "Amount to pay"

    assert_select "h4", text: "Standard method (本則課税)"
    assert_select "h4", text: "20% special measure (2割特例)"
    assert_select "h4 span[lang=ja]", text: "2割特例"
    assert_select "span", text: "Used for this year", count: 1
    assert_select "h3", text: "For reference: each method"
    assert_select "#consumption-tax-unset", text: /20% special measure \(2割特例\), the method this year allows that gives the lowest amount/ do
      assert_select "a[href='#{edit_fiscal_year_path(@fiscal_year)}']", text: "Choose it in the year's settings"
    end
    assert_select "#estimated-rules", count: 0 # 2026's 所得税 and 消費税 are known
  end

  test "2027's surtax is two taxes, and its special measure is the 3割特例" do
    user.update!(locale: "en")
    later = book.fiscal_years.create!(year: 2027)
    later.revenues.create!(client_name: "クライアントA", amount: 5_500_000, date: Date.new(2027, 4, 1))
    get tax_summary_fiscal_year_url(later)

    assert_select "span", text: "Special reconstruction income tax (復興特別所得税), 1.1%, and Special defense income tax (防衛特別所得税), 1%"
    assert_select "h4", text: "30% special measure (3割特例)"
    assert_select "h4", text: "20% special measure (2割特例)", count: 0
  end

  test "the tax reserve explains itself in English" do
    user.update!(locale: "en")
    get tax_reserve_fiscal_year_url(@fiscal_year)

    assert_select "h1", text: "2026 Tax reserve"
    assert_select "h2", text: "Recommended tax reserve"
    assert_select "p", text: "Resident tax (住民税), estimate"
    assert_select "p", text: "When to pay: by March 15 of the following year"
    assert_select "p", text: "* Consumption tax (消費税) has no setting for this year yet, so the 20% special measure (2割特例), the lowest the year allows, is used."
    # 住民税 and 国保 on 2026's income are levied in 2027, whose rates aren't known yet.
    assert_select "#estimated-rules", text: /Resident tax \(住民税\): fiscal 2026; National Health Insurance \(国民健康保険\): fiscal 2026/
    assert_select "li", text: /an income-based levy \(所得割\) of 10% plus a per-capita levy \(均等割\) of ¥5,000/
    assert_select "li", text: /\AEstimated tax prepayments \(予定納税\)/
    assert_select "li span[lang=ja]", text: "予定納税"
  end

  test "deductions are listed, and confirmed before deleting, in English" do
    user.update!(locale: "en")
    get fiscal_year_deductions_url(@fiscal_year)

    assert_select "h1", text: "Income deductions (所得控除)"
    assert_select "h1 span[lang=ja]", text: "所得控除"
    assert_select "span", text: "Basic deduction (基礎控除)"
    assert_select "td", text: "National Pension (国民年金)"
    assert_select "button[data-turbo-confirm=?]", "Delete “National Pension (国民年金)”, ¥199,320?", text: "Delete"

    get fiscal_year_salary_income_url(@fiscal_year)
    assert_select "h1", text: "Salary income (給与所得)"
    assert_select "span", text: "Gross salary (支払金額)"

    get edit_fiscal_year_salary_income_url(@fiscal_year)
    assert_select "p", text: "The “Social insurance premiums, etc. (社会保険料等の金額)” box on the withholding slip (源泉徴収票)"
  end

  test "saving a deduction is acknowledged in the user's language" do
    user.update!(locale: "en")
    post fiscal_year_deductions_url(@fiscal_year), params: { deduction: { deduction_type: "medical", amount: 120_000 } }
    follow_redirect!
    assert_select "p", text: "Deduction saved."
    assert_select "td", text: "Medical expense deduction (医療費控除)"

    user.update!(locale: "ja")
    delete fiscal_year_deduction_url(@fiscal_year, @deduction)
    follow_redirect!
    assert_select "p", text: "控除を削除しました。"
  end

  test "in Japanese the same pages show the terms alone" do
    get tax_summary_fiscal_year_url(@fiscal_year)
    assert_select "h1", text: "2026年 税額計算結果"
    assert_select "h2", text: "所得税 最終結果"
    assert_select "p", text: /\A納付: ¥[\d,]+\z/
    assert_select "span", text: "課税所得"
    assert_select "span", text: "源泉徴収税額 給与"
    assert_select "h4", text: "本則課税"
    assert_select "main span[lang]", count: 0

    get tax_reserve_fiscal_year_url(@fiscal_year)
    assert_select "h1", text: "2026年 納税準備"
    assert_select "p", text: "※ 消費税はこの年の設定がまだないため、使える方式のうち最も低い額になる2割特例で計算しています。"
    assert_select "#estimated-rules", text: /住民税: 2026年度、国民健康保険: 2026年度/
    assert_select "li", text: "前年実績に基づく予定納税（所得税・消費税の中間納付）は含みません。"
    assert_select "main span[lang]", count: 0

    get fiscal_year_deductions_url(@fiscal_year)
    assert_select "h1", text: "所得控除"
    assert_select "span", text: "社会保険料控除"
    assert_select "button[data-turbo-confirm=?]", "「国民年金」¥199,320 を削除しますか？", text: "削除"
    assert_select "main span[lang]", count: 0
  end
end
