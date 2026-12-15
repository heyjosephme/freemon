# frozen_string_literal: true

require "application_system_test_case"

# Runs in a real browser: 元入金 is worked out as the amounts are typed.
class OpeningBalancesTest < ApplicationSystemTestCase
  setup { sign_in }

  test "元入金 follows the amounts as they are typed, and is what gets saved" do
    fiscal_year = book.fiscal_years.create!(year: 2099)
    book.update!(cash_managed: true) # so that 現金 is on the page
    book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567")

    visit edit_fiscal_year_path(fiscal_year)
    click_on "期首残高を入力 →"
    assert_selector "h1", text: "2099年 期首残高"
    assert_selector "#opening-capital", text: "¥0"

    fill_in "102-1 普通預金（事業用）", with: "1200000"
    fill_in "101 現金", with: "30000"
    assert_selector "#opening-capital", text: "¥1,230,000"

    fill_in "202 未払金", with: "1500000"
    assert_selector "#opening-capital", text: "-¥270,000" # owing more than is owned

    fill_in "202 未払金", with: "80000"
    assert_selector "#opening-capital", text: "¥1,150,000"

    click_on "保存"
    assert_text "期首残高を保存しました。"
    assert_field "102-1 普通預金（事業用）", with: "1200000"
    assert_selector "#opening-capital", text: "¥1,150,000"

    click_on "貸借対照表"
    assert_text "資産 = 負債 + 資本 ✓"
    assert_text "元入金（期首）"
  end
end
