# frozen_string_literal: true

require "test_helper"

class DemoModeTest < ActionDispatch::IntegrationTest
  setup { sign_in }

  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2099)
  end

  teardown do
    Rails.configuration.x.demo = false
  end

  test "outside the demo there's no banner and forms take uploads" do
    get new_fiscal_year_expense_url(@fiscal_year)

    assert_select "#demo-banner", count: 0
    assert_select "input[type=file]"
  end

  test "the demo shows a banner and offers no upload fields" do
    Rails.configuration.x.demo = true

    get new_fiscal_year_expense_url(@fiscal_year)
    assert_select "#demo-banner", text: /サンプルデータ/
    assert_select "input[type=file]", count: 0

    get new_fiscal_year_revenue_url(@fiscal_year)
    assert_select "input[type=file]", count: 0
  end

  test "the demo saves an entry but drops any file posted with it" do
    Rails.configuration.x.demo = true

    post fiscal_year_expenses_url(@fiscal_year), params: { expense: {
      description: "文房具", amount: 1_000, date: "2099-01-10", receipts: [ file_fixture_upload("document.pdf", "application/pdf") ]
    } }
    post fiscal_year_revenues_url(@fiscal_year), params: { revenue: {
      client_name: "テスト社", amount: 10_000, date: "2099-01-31", invoices: [ file_fixture_upload("document.pdf", "application/pdf") ]
    } }

    assert_not @fiscal_year.expenses.sole.receipts.attached?
    assert_not @fiscal_year.revenues.sole.invoices.attached?
    assert_equal 0, ActiveStorage::Blob.count
  end
end
