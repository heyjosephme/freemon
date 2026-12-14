# frozen_string_literal: true

require "test_helper"

# The reports and the journal as someone who reads English sees them: the
# page's own words in English, official terms followed by their original, and
# what is bookkeeping data (account names, the descriptions the app writes)
# left in Japanese and marked as Japanese.
class ReportsInEnglishTest < ActionDispatch::IntegrationTest
  setup do
    user.update!(locale: "en")
    @fiscal_year = book.fiscal_years.create!(year: 2099)
    @sale = @fiscal_year.revenues.create!(client_name: "テスト社", amount: 1_100_000, date: Date.new(2099, 3, 31))
    @fiscal_year.expenses.create!(description: "カメラ", amount: 350_000, category: :equipment, kind: :asset,
                                  accounting_method: :small_asset_special, useful_life: 5, date: Date.new(2099, 7, 1))
    sign_in
  end

  test "the income statement" do
    get income_statement_fiscal_year_url(@fiscal_year)

    assert_select "html[lang=en]"
    assert_select "h1", text: "2099 Income statement (損益計算書)"
    assert_select "h1 span[lang=ja]", text: "損益計算書"
    assert_select "h3", text: "Revenue (収益)"
    assert_select "span", text: "401 Sales (売上高)"
    assert_select "span", text: "Total revenue"
    assert_select "h3", text: "Net income (当期純利益)"
  end

  test "the balance sheet" do
    get balance_sheet_fiscal_year_url(@fiscal_year)

    assert_select "h1", text: "2099 Balance sheet (貸借対照表)"
    assert_select "h1 span[lang=ja]", text: "貸借対照表"
    assert_select "span", text: "103 Accounts receivable (売掛金)"
    assert_select "span span[lang=ja]", text: "売掛金"
    assert_select "h4", text: "Liabilities (負債)"
    assert_select "span", text: "Opening capital (元入金), start of year"
    assert_select "p", text: "Assets = liabilities + equity ✓"
  end

  test "the journal leaves what the app wrote in Japanese, and a manual entry as its author wrote it" do
    manual = @fiscal_year.journal_entries.create!(date: Date.new(2099, 1, 5), description: "Opening cash", lines_attributes: [
      { account: book.accounts.find_by!(code: "102"), side: :debit, amount: 50_000 },
      { account: book.accounts.find_by!(code: "290"), side: :credit, amount: 50_000 }
    ])

    get journal_fiscal_year_url(@fiscal_year)
    assert_select "h1", text: "2099 Journal (仕訳帳)"
    assert_select "h1 span[lang=ja]", text: "仕訳帳"
    assert_select "th", text: "Debit account"
    assert_select "td", text: "102 Ordinary deposits (普通預金)"
    assert_select "td[lang=ja]", text: "売上: テスト社"
    assert_select "td:not([lang])", text: "Opening cash"

    get fiscal_year_journal_entries_url(@fiscal_year)
    assert_select "td span[lang=ja]", text: "売上: テスト社"
    assert_select "td", text: /売上: テスト社\s*\(automatic\)/
    assert_select "td span[lang]", text: "Opening cash", count: 0
    assert_select "a[href=?]", edit_fiscal_year_journal_entry_path(@fiscal_year, manual), text: "Edit"

    get general_ledger_fiscal_year_url(@fiscal_year, account_id: book.accounts.find_by!(code: "102").id)
    assert_select "h2", text: "102 Ordinary deposits (普通預金) · Assets (資産)"
    assert_select "th", text: "Debit (借方)"
    assert_select "td:not([lang])", text: "Opening cash"
  end

  test "the 償却資産税 and 減価償却 pages" do
    get fixed_asset_tax_fiscal_year_url(@fiscal_year)

    assert_select "h1", text: "FY2100 Fixed asset tax on depreciable assets (償却資産税)"
    assert_select "h1 span[lang=ja]", text: "償却資産税"
    assert_equal [ "カメラ", "Jul 2099", "¥350,000", "Small-asset special measure", "5 years", "0.369", "¥285,250" ],
                 css_select("tbody tr td").map { |cell| cell.text.strip }
    assert_select "p", text: "The tax base is below the tax-exempt threshold (免税点) of ¥1,800,000, so no tax is expected."
    assert_select "p", text: /\ABy February 1, 2100, declare the assets you hold on January 1, 2100 / # January 31st is a Sunday

    get depreciation_fiscal_year_url(@fiscal_year)
    assert_select "h1", text: "2099 Depreciation expense (減価償却費) calculation"
    assert_select "h2", text: "Special measure for small depreciable assets (少額減価償却資産の特例)"
    assert_select "a[href=?]", fixed_asset_tax_fiscal_year_path(@fiscal_year), text: "fixed asset tax on depreciable assets (償却資産税)"
  end

  test "an asset without a useful life is listed in English, with a count of years for the ones that have one" do
    @fiscal_year.expenses.create!(description: "モニター", amount: 150_000, category: :equipment, kind: :asset,
                                  accounting_method: :small_asset_special, date: Date.new(2099, 8, 1))

    get fixed_asset_tax_fiscal_year_url(@fiscal_year)

    assert_select "strong", text: "Some assets have no useful life (耐用年数) entered."
    assert_select "a", text: "モニター (¥150,000)"
  end

  test "flash messages" do
    post accounts_url, params: { account: { code: "598", name: "会議費", name_en: "Meetings", account_type: "expense" } }
    follow_redirect!
    assert_select "p", text: "The account (勘定科目) has been created."

    get edit_fiscal_year_journal_entry_url(@fiscal_year, @sale.journal_entry)
    follow_redirect!
    assert_select "p", text: "A journal entry generated automatically can't be edited. Edit the sale or expense it came from."
  end
end
