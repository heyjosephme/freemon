# frozen_string_literal: true

require "application_system_test_case"

# Editing a manual entry's lines through its form, as the form is rendered:
# a line ticked 削除 is on its way out, so the balance is that of the lines
# that remain. (The ✕ button ticks the box; without JavaScript the box is
# what the browser sends.)
class JournalEntryLinesTest < ApplicationSystemTestCase
  driven_by :rack_test

  setup do
    sign_in
    @fiscal_year = book.fiscal_years.create!(year: 2028)
    @entry = @fiscal_year.journal_entries.create!(date: Date.new(2028, 1, 5), description: "振替", lines_attributes: [
      { account: account("101"), side: :debit, amount: 1_000 },
      { account: account("102"), side: :credit, amount: 600 }, { account: account("290"), side: :credit, amount: 400 }
    ])
  end

  test "removing a line of a balanced entry is refused: what remains doesn't balance" do
    visit edit_fiscal_year_journal_entry_path(@fiscal_year, @entry)
    remove_line 3
    click_on "更新"

    assert_text "借方合計と貸方合計が一致しません"
    assert_equal [ 1_000, 600, 400 ], @entry.reload.lines.order(:id).map(&:amount)
    assert_equal 1, book.ledger_versions.of_entries.count, "nothing was recorded either"
  end

  test "removing a line and making the rest balance is saved" do
    visit edit_fiscal_year_journal_entry_path(@fiscal_year, @entry)
    remove_line 3
    within(all(".line-fields")[1]) { fill_in "金額", with: "1000" }
    click_on "更新"

    assert_text "仕訳を更新しました。"
    assert_equal [ [ "debit", 1_000 ], [ "credit", 1_000 ] ], @entry.reload.lines.order(:id).map { |line| [ line.side, line.amount ] }
    assert_equal [ 1_000, 1_000 ], [ @entry.total_debits, @entry.total_credits ]
    assert_equal %w[created corrected], book.ledger_versions.of_entries.order(:version).map(&:event)
  end

  test "an entry can't be left without lines" do
    visit edit_fiscal_year_journal_entry_path(@fiscal_year, @entry)
    (1..3).each { |number| remove_line number }
    click_on "更新"

    assert_text "仕訳には明細が必要です。借方と貸方を入力してください"
    assert_equal 3, @entry.reload.lines.count
  end

  test "a new entry with no line filled in is not saved" do
    visit new_fiscal_year_journal_entry_path(@fiscal_year)
    fill_in "摘要", with: "からの仕訳"
    click_on "登録"

    assert_selector "h1", text: "手動仕訳の追加" # the form again
    assert_not @fiscal_year.journal_entries.exists?(description: "からの仕訳")
  end

  test "an entry built without any line is refused by the model itself" do
    entry = @fiscal_year.journal_entries.build(date: Date.new(2028, 1, 5), description: "からの仕訳")

    assert_not entry.save
    assert_equal [ "仕訳には明細が必要です。借方と貸方を入力してください" ], entry.errors[:base]
  end

  private

  def account(code) = book.accounts.find_by!(code: code)

  # Ticks the 削除 box of the nth line, which the page hides behind its ✕.
  def remove_line(number)
    all(".line-fields")[number - 1].find("input[type=checkbox][name$='[_destroy]']", visible: :all).check
  end
end
