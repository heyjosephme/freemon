# frozen_string_literal: true

require "application_system_test_case"

# Runs in a real browser: the line that says whether 借方 and 貸方 agree is
# JavaScript. The script has no text of its own; the page hands it the
# sentences in the language it was rendered in.
class JournalEntryFormTest < ApplicationSystemTestCase
  setup { @fiscal_year = book.fiscal_years.create!(year: 2099) }

  test "the balance line follows the amounts as they are typed, and a balanced entry is saved" do
    sign_in
    visit new_fiscal_year_journal_entry_path(@fiscal_year)
    assert_selector ".text-muted", text: "借方・貸方の合計が一致する必要があります。"

    fill_in "摘要", with: "開業資金"
    first_line, second_line = all(".line-fields").to_a
    within(first_line) do
      select "101 現金", from: "勘定科目"
      select "借方", from: "借/貸"
      fill_in "金額", with: "1000"
    end
    assert_selector ".text-negative", text: "借方 ¥1,000 ≠ 貸方 ¥0"

    within(second_line) do
      select "290 事業主借", from: "勘定科目"
      select "貸方", from: "借/貸"
      fill_in "金額", with: "1000"
    end
    assert_selector ".text-positive", text: "借方 ¥1,000 = 貸方 ¥1,000 ✓"

    click_on "登録"
    assert_text "仕訳を登録しました。"
    assert_text "開業資金"
  end

  test "in English the balance line is English" do
    user.update!(locale: "en")
    sign_in
    visit new_fiscal_year_journal_entry_path(@fiscal_year)
    assert_selector "html[lang=en]"
    assert_selector ".text-muted", text: "Total debits and total credits must be equal."

    first_line, second_line = all(".line-fields").to_a
    within(first_line) { fill_in "Amount", with: "1000" }
    assert_selector ".text-negative", text: "Debits ¥1,000 ≠ credits ¥0"

    within(second_line) do
      select "Credit (貸方)", from: "Debit / credit"
      fill_in "Amount", with: "1000"
    end
    assert_selector ".text-positive", text: "Debits ¥1,000 = credits ¥1,000 ✓"
  end
end
