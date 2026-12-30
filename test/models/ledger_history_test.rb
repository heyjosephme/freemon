# frozen_string_literal: true

require "test_helper"

# The history behind the books: every creation, correction and deletion of a
# journal entry leaves a version, whichever way the entry was written.
class LedgerHistoryTest < ActiveSupport::TestCase
  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2025)
  end

  test "a new entry gets the book's next number, its 入力日 and a first version with everything it says" do
    expense = create_expense(amount: 10_000, business_ratio: 80)
    entry = expense.journal_entries.sole
    version = versions(entry).sole

    assert_equal 1, entry.number
    assert_equal [ "created", 1 ], [ version.event, version.version ]
    assert_equal({ "year" => 2025, "date" => "2025-07-01", "description" => "経費: 設備", "lines" => [
      { "account_id" => account("510").id, "account_code" => "510", "account_name" => "雑費", "side" => "debit", "amount" => 8_000 },
      { "account_id" => account("190").id, "account_code" => "190", "account_name" => "事業主貸", "side" => "debit", "amount" => 2_000 },
      { "account_id" => account("102").id, "account_code" => "102", "account_name" => "普通預金", "side" => "credit", "amount" => 10_000 }
    ] }, version.content)
    assert_equal [ "Expense", expense.id, "payment" ], [ version.source_type, version.source_id, version.role ]
    assert_equal [ "Expense", expense.id, "created" ], [ version.trigger_type, version.trigger_id, version.trigger_event ]
    assert_equal version.recorded_at, entry.reload.entered_at
    assert_in_delta Time.current, version.recorded_at, 5.seconds
  end

  test "saving again without changing the entry records nothing" do
    expense = create_expense(amount: 10_000)

    assert_no_difference -> { LedgerVersion.count } do
      expense.update!(payee: "文具店", purchase_channel: :online)
      expense.save!
      @fiscal_year.save!
    end
  end

  test "a correction adds a version and keeps the one before it" do
    expense = create_expense(amount: 10_000)
    entry = expense.journal_entries.sole
    entered_at = entry.reload.entered_at

    expense.update!(amount: 12_000, description: "机")

    first, second = versions(entry).to_a
    assert_equal [ "created", "corrected" ], [ first.event, second.event ]
    assert_equal [ "経費: 設備", [ 10_000, 10_000 ] ], [ first.content["description"], amounts(first) ]
    assert_equal [ "経費: 机", [ 12_000, 12_000 ] ], [ second.content["description"], amounts(second) ]
    assert_equal [ "Expense", expense.id, "updated" ], [ second.trigger_type, second.trigger_id, second.trigger_event ]
    assert_equal [ 1, entered_at ], entry.reload.then { |it| [ it.number, it.entered_at ] }, "the number and the 入力日 never move"
  end

  test "deleting an expense leaves its entry's last content, and the year's 消費税 is corrected because of it" do
    @fiscal_year.update!(consumption_tax_method: :standard)
    @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 6, 1))
    expense = create_expense(amount: 110_000, invoice_eligible: true)
    entry = expense.journal_entries.sole
    accrual = JournalEntry.where(source: @fiscal_year).sole

    expense.destroy!

    deleted = versions(entry).last
    assert_equal [ "deleted", 2, [ 110_000, 110_000 ] ], [ deleted.event, deleted.version, amounts(deleted) ]
    assert_equal [ "Expense", expense.id, "destroyed" ], [ deleted.trigger_type, deleted.trigger_id, deleted.trigger_event ]
    corrected = versions(accrual).last
    assert_equal [ "corrected", [ 100_000, 100_000 ] ], [ corrected.event, amounts(corrected) ] # back to 1,100,000 × 10 / 110
    assert_equal [ "Expense", expense.id, "destroyed" ], [ corrected.trigger_type, corrected.trigger_id, corrected.trigger_event ]
  end

  test "a manual entry is recorded when it is written, when its lines change and when it is deleted, with no cause" do
    entry = @fiscal_year.journal_entries.create!(date: Date.new(2025, 1, 5), description: "振替", lines_attributes: [
      { account: account("101"), side: :debit, amount: 1_000 }, { account: account("102"), side: :credit, amount: 1_000 }
    ])
    debit, credit = entry.lines.order(:id).to_a

    entry.update!(lines_attributes: [ { id: debit.id, amount: 700 }, { id: credit.id, amount: 700, account: account("290") } ])
    entry.destroy!

    assert_equal %w[created corrected deleted], versions(entry).map(&:event)
    assert_equal [ [ 1_000, 1_000 ], [ 700, 700 ], [ 700, 700 ] ], versions(entry).map { |version| amounts(version) }
    assert_equal %w[101 290], versions(entry).second.content["lines"].map { |line| line["account_code"] }
    assert_equal [ nil ], versions(entry).map(&:trigger_type).uniq
  end

  test "期首残高: saved, changed and cleared, each put down to the book" do
    save_balances("102" => "10000")
    entry = book.opening_entry
    save_balances("102" => "10000")
    save_balances("102" => "25000")
    save_balances("102" => "")

    assert_equal %w[created corrected deleted], versions(entry).map(&:event)
    assert_equal [ [ "Book", book.id, "updated" ] ], versions(entry).map { |version| [ version.trigger_type, version.trigger_id, version.trigger_event ] }.uniq
  end

  test "a new year's own entries are created because of it, and the 開始仕訳 moving to it is a correction" do
    save_balances("102" => "10000")
    pc = create_expense(amount: 500_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4)

    earlier = book.fiscal_years.create!(year: 2024)
    later = book.fiscal_years.create!(year: 2026)

    moved = versions(book.opening_entry).last
    assert_equal [ "corrected", 2024, "2024-01-01" ], [ moved.event, moved.content["year"], moved.content["date"] ]
    assert_equal [ "FiscalYear", earlier.id, "created" ], [ moved.trigger_type, moved.trigger_id, moved.trigger_event ]
    depreciation = versions(pc.journal_entries.find_by!(role: "depreciation:2026")).sole
    assert_equal [ "created", "FiscalYear", later.id, "created" ],
                 [ depreciation.event, depreciation.trigger_type, depreciation.trigger_id, depreciation.trigger_event ]
  end

  test "a year that holds only what the app posted can be deleted: its entries go, each leaving its last version" do
    @fiscal_year.update!(consumption_tax_method: :standard)
    following = book.fiscal_years.create!(year: 2026)
    sale = @fiscal_year.revenues.create!(client_name: "取引先", amount: 1_100_000, date: Date.new(2025, 12, 20), received_on: Date.new(2026, 1, 31))
    create_expense(amount: 500_000, kind: :asset, accounting_method: :normal_depreciation, useful_life: 4)
    in_2026 = following.journal_entries.order(:id).to_a
    assert_equal %w[collection consumption_tax_payment depreciation:2026], in_2026.map(&:role).sort
    kept = @fiscal_year.journal_entries.order(:id).map { |entry| [ entry.id, versions(entry).count ] }

    following.destroy!

    in_2026.each do |entry|
      last = versions(entry).last
      assert_equal [ "deleted", "FiscalYear", following.id, "destroyed" ], [ last.event, last.trigger_type, last.trigger_id, last.trigger_event ]
      assert_equal 2026, last.content["year"]
    end
    assert_equal sale.id, book.ledger_versions.find_by!(role: "collection", event: "deleted").source_id
    assert_equal kept, @fiscal_year.journal_entries.order(:id).map { |entry| [ entry.id, versions(entry).count ] }, "2025's own entries are as they were"

    # Made again, the year gets its entries again, under new numbers: a deleted entry's number isn't given twice.
    again = book.fiscal_years.create!(year: 2026)
    assert_empty again.journal_entries.pluck(:number) & in_2026.map(&:number)
    assert_equal 3, again.journal_entries.count
  end

  test "a year with an expense, a sale or a manual entry can't be deleted, and says why" do
    with_expense = @fiscal_year
    create_expense
    with_sale = book.fiscal_years.create!(year: 2026)
    with_sale.revenues.create!(client_name: "取引先", amount: 1_100, date: Date.new(2026, 6, 1))
    with_manual = book.fiscal_years.create!(year: 2027)
    with_manual.journal_entries.create!(date: Date.new(2027, 1, 5), description: "振替", lines_attributes: [
      { account: account("101"), side: :debit, amount: 1_000 }, { account: account("102"), side: :credit, amount: 1_000 }
    ])
    save_balances("102" => "10000")

    assert_no_difference [ -> { FiscalYear.count }, -> { JournalEntry.count }, -> { LedgerVersion.count } ] do
      [ with_expense, with_sale, with_manual ].each do |fiscal_year|
        assert_not fiscal_year.destroy
        assert_equal [ "経費・売上・手動仕訳のある年度は削除できません。帳簿は保存しておく必要があります。" ], fiscal_year.errors[:base]
        assert_raises(ActiveRecord::RecordNotDestroyed) { fiscal_year.destroy! }
      end
    end
    assert_equal with_expense, book.opening_entry.fiscal_year, "the 開始仕訳 didn't move for a deletion that didn't happen"
  end

  test "an empty earliest year can be deleted, and the 開始仕訳 goes on to the next" do
    following = book.fiscal_years.create!(year: 2026)
    save_balances("102" => "10000")

    @fiscal_year.destroy!

    moved = versions(book.opening_entry).last
    assert_equal [ "corrected", 2026, "FiscalYear", "destroyed" ], [ moved.event, moved.content["year"], moved.trigger_type, moved.trigger_event ]
    assert_equal following, book.opening_entry.fiscal_year
  end

  # --- numbers

  test "numbers run per book, in the order entries are made, and a deleted entry's number is not given again" do
    other = create_book
    other_year = other.fiscal_years.create!(year: 2025)
    first = create_expense
    theirs = other_year.expenses.create!(description: "設備", amount: 1, date: Date.new(2025, 7, 1))
    second = create_expense

    assert_equal [ 1, 2 ], [ first, second ].map { |expense| expense.journal_entries.sole.number }
    assert_equal 1, theirs.journal_entries.sole.number

    second.destroy!
    assert_equal 3, create_expense.journal_entries.sole.number
    assert_equal [ 4, 2 ], [ book.reload.next_entry_number, other.reload.next_entry_number ]
  end

  test "a save that fails gives its number back" do
    create_expense

    ApplicationRecord.transaction(requires_new: true) do
      assert_equal 2, create_expense.journal_entries.sole.number
      raise ActiveRecord::Rollback
    end
    unbalanced = @fiscal_year.journal_entries.build(date: Date.new(2025, 1, 5), description: "振替", lines_attributes: [
      { account: account("101"), side: :debit, amount: 1_000 }, { account: account("102"), side: :credit, amount: 900 }
    ])
    assert_not unbalanced.save

    assert_equal 2, create_expense.journal_entries.sole.number
    assert_equal [ 1, 2 ], book.ledger_versions.of_entries.pluck(:record_number).sort, "the save that was undone left no version either"
  end

  test "the query cache can't hand the same number out twice, or hide a version that was just added" do
    ActiveRecord::Base.cache do
      assert_equal [ 1, 2, 3 ], 3.times.map { create_expense.journal_entries.sole.number }

      expense = create_expense(amount: 10_000)
      entry = expense.journal_entries.sole
      assert_empty LedgerHistory.inconsistencies(book)
      expense.update!(amount: 11_000)
      expense.update!(amount: 12_000)
      assert_empty LedgerHistory.inconsistencies(book)
      expense.destroy!

      assert_equal [ [ 1, "created" ], [ 2, "corrected" ], [ 3, "corrected" ], [ 4, "deleted" ] ], versions(entry).pluck(:version, :event)
      assert_empty LedgerHistory.inconsistencies(book)
    end
  end

  test "a number can't be written again" do
    entry = create_expense.journal_entries.sole

    assert_raises(ActiveRecord::ReadonlyAttributeError) { entry.update!(number: 99) }
    assert_raises(ActiveRecord::ReadonlyAttributeError) { entry.update!(entered_at: 1.year.ago) }
  end

  # --- together or not at all

  test "when the version can't be written, nothing is saved" do
    create_expense
    book.update_columns(next_entry_number: 1) # the next entry would take a number that has a history

    assert_no_difference [ -> { Expense.count }, -> { JournalEntry.count }, -> { LedgerVersion.count } ] do
      assert_raises(LedgerHistory::NumberTaken) { ApplicationRecord.transaction(requires_new: true) { create_expense } }
    end
  end

  test "when the save is undone after the version was written, the version goes with it" do
    expense = create_expense(amount: 10_000)

    assert_no_difference -> { LedgerVersion.count } do
      ApplicationRecord.transaction(requires_new: true) do
        expense.update!(amount: 12_000)
        assert_equal 2, versions(expense.journal_entries.sole).count
        raise ActiveRecord::Rollback
      end
    end
    assert_equal 10_000, expense.reload.amount
  end

  test "an entry with no history can be neither corrected nor deleted" do
    expense = create_expense
    entry = expense.journal_entries.sole
    stray = @fiscal_year.journal_entries.new(date: entry.date, description: "履歴のない仕訳")
    JournalEntry.insert_all!([ stray.attributes.except("id").merge("number" => 77, "created_at" => Time.current, "updated_at" => Time.current) ])
    stray = @fiscal_year.journal_entries.find_by!(number: 77)
    stamps = { journal_entry_id: stray.id, amount: 500, created_at: Time.current, updated_at: Time.current }
    JournalEntryLine.insert_all!([ stamps.merge(account_id: account("101").id, side: 0), stamps.merge(account_id: account("102").id, side: 1) ])

    assert_raises(LedgerHistory::MissingHistory) { ApplicationRecord.transaction(requires_new: true) { stray.update!(description: "直した") } }
    assert_raises(LedgerHistory::MissingHistory) { ApplicationRecord.transaction(requires_new: true) { stray.destroy! } }
    assert_equal "履歴のない仕訳", stray.reload.description
    assert_equal [ [ :no_history, 77 ] ], LedgerHistory.inconsistencies(book)
    journal_tampered_with
  end

  # --- accounts

  test "renaming an account corrects no entry: a later save of something else records nothing" do
    expense = create_expense(amount: 10_000)
    entry = expense.journal_entries.sole

    account("510").update!(name: "その他の経費", name_en: "Other")
    assert_empty LedgerHistory.inconsistencies(book)
    assert_no_difference -> { LedgerVersion.count } do
      expense.update!(payee: "文具店")
      JournalEntrySync.sync(expense)
    end
    assert_empty LedgerHistory.inconsistencies(book)

    # The name of the day is kept: the next real correction records the new one beside the old.
    expense.update!(amount: 12_000)
    assert_equal [ %w[510 雑費], %w[510 その他の経費] ], versions(entry).map { |version| version.content["lines"].first.values_at("account_code", "account_name") }
  end

  test "every account of a new book is in the history from the start, put down to the book" do
    made = book.accounts.order(:code).to_a
    recorded = book.ledger_versions.of_accounts.order(:record_number).to_a

    assert_equal [ 24, 24 ], [ made.size, recorded.size ]
    assert_equal made.map(&:id).sort, recorded.map(&:record_number)
    assert_equal [ [ "created", 1, "Book", book.id, "created" ] ], recorded.map { |version| [ version.event, version.version, version.trigger_type, version.trigger_id, version.trigger_event ] }.uniq
    assert_equal({ "code" => "510", "name" => "雑費", "account_type" => "expense" }, account_versions(account("510")).sole.content)
  end

  test "a bank account's own account is recorded when it is made and when the bank account renames it" do
    bank = book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", number: "1234567")
    bank.update!(holder: "ヤマダ タロウ") # nothing of the account's
    bank.update!(label: "メイン")

    created, renamed = account_versions(bank.account).to_a
    assert_equal [ "created", { "code" => "102-1", "name" => "普通預金（事業用）", "account_type" => "asset" } ], [ created.event, created.content ]
    assert_equal [ "corrected", "普通預金（メイン）" ], [ renamed.event, renamed.content["name"] ]
    # The account is made just before the bank account is saved, which has no id yet; bank_accounts.account_id is the link.
    assert_equal [ [ "BankAccount", nil, "created" ], [ "BankAccount", bank.id, "updated" ] ],
                 [ created, renamed ].map { |version| [ version.trigger_type, version.trigger_id, version.trigger_event ] }
  end

  test "an account's name, code and type are its history; its English name and a save without changes are not" do
    added = book.accounts.create!(code: "520", name: "研修費", account_type: :expense)
    assert_equal [ "created", nil ], account_versions(added).sole.then { |version| [ version.event, version.trigger_type ] }

    assert_no_difference -> { LedgerVersion.count } do
      added.update!(name_en: "Training")
      added.save!
      added.update!(name: "研修費", system_default: false)
    end
    added.update!(name: "研修・セミナー費")
    added.update!(account_type: :asset)
    added.update!(code: "521")

    assert_equal [ %w[created 520 研修費 expense], %w[corrected 520 研修・セミナー費 expense], %w[corrected 520 研修・セミナー費 asset],
                   %w[corrected 521 研修・セミナー費 asset] ],
                 account_versions(added).map { |version| [ version.event, *version.content.values_at("code", "name", "account_type") ] }
    assert_empty LedgerHistory.inconsistencies(book)

    added.destroy!
    assert_equal [ "deleted", "521" ], account_versions(added).last.then { |version| [ version.event, version.content["code"] ] }
  end

  test "an account written around the history is found, and can't be changed until it has one" do
    renamed, stray_id = account("510"), nil
    renamed.update_columns(name: "書き換えた科目")
    stamps = { book_id: book.id, account_type: 4, created_at: Time.current, updated_at: Time.current }
    stray_id = Account.insert_all!([ stamps.merge(code: "599", name: "履歴のない科目") ]).rows.first.first
    stray = book.accounts.find(stray_id)

    assert_equal [ [ :account_differs_from_history, renamed.id ], [ :account_without_history, stray.id ] ], LedgerHistory.inconsistencies(book)
    assert_raises(LedgerHistory::MissingHistory) { ApplicationRecord.transaction(requires_new: true) { stray.update!(name: "直した") } }
    assert_equal "履歴のない科目", stray.reload.name
    assert_empty LedgerHistory.inconsistencies(create_book)
    journal_tampered_with
  end

  # --- who

  test "a version names the signed-in user, and nobody outside a request" do
    create_expense
    LedgerHistory.actor = user
    create_expense

    assert_equal [ nil, user.id ], book.ledger_versions.of_entries.order(:id).pluck(:user_id)
  ensure
    LedgerHistory.actor = nil
  end

  test "the cause is the outermost record, and is gone when its save is over" do
    assert_nil LedgerHistory::Context.cause
    LedgerHistory.caused_by(book, "updated") do
      create_expense
      assert_equal [ book, "updated" ], LedgerHistory::Context.cause
    end

    assert_nil LedgerHistory::Context.cause
    assert_equal [ "Book", "updated" ], book.ledger_versions.of_entries.sole.then { |version| [ version.trigger_type, version.trigger_event ] }
    assert_raises(ActiveRecord::RecordInvalid) { @fiscal_year.expenses.create!(description: "", amount: 1, date: Date.new(2025, 7, 1)) }
    assert_nil LedgerHistory::Context.cause, "also after a save that failed"
  end

  # --- what the check finds

  test "inconsistencies names what was written around the history" do
    kept, changed, relined, removed = 4.times.map { create_expense(amount: 10_000).journal_entries.sole }
    assert_empty LedgerHistory.inconsistencies(book)

    changed.update_columns(description: "書き換え")
    relined.lines.each { |line| line.update_columns(amount: 9_000) }
    removed.lines.delete_all
    removed.delete

    assert_equal [ [ :differs_from_history, changed.number ], [ :differs_from_history, relined.number ], [ :gone_without_a_version, removed.number ] ],
                 LedgerHistory.inconsistencies(book)
    assert_empty LedgerHistory.inconsistencies(create_book), "another book's history is its own"
    assert kept
    journal_tampered_with
  end

  test "entries that don't balance, or have no lines, can be counted in what is stored" do
    balanced, lopsided, empty = 3.times.map { create_expense(amount: 10_000).journal_entries.sole }
    lopsided.lines.find(&:credit?).update_columns(amount: 9_000)
    empty.lines.delete_all

    assert_equal [ lopsided ], book.journal_entries.unbalanced.to_a
    assert_equal [ empty ], book.journal_entries.without_lines.to_a
    assert balanced
    journal_tampered_with
  end

  test "a version can't be changed through its model either" do
    version = versions(create_expense.journal_entries.sole).sole

    assert_raises(ActiveRecord::ReadOnlyRecord) { version.update!(event: "deleted") }
    assert_raises(ActiveRecord::ReadOnlyRecord) { version.destroy! }
  end

  private

  def create_expense(**attributes)
    @fiscal_year.expenses.create!({ description: "設備", amount: 10_000, category: :other, date: Date.new(2025, 7, 1) }.merge(attributes))
  end

  def account_versions(account) = book.ledger_versions.of(LedgerHistory::ACCOUNT, account.id)

  def versions(entry) = book.ledger_versions.of(LedgerHistory::JOURNAL_ENTRY, entry.number)

  # [debits, credits] of a version.
  def amounts(version)
    %w[debit credit].map { |side| version.content["lines"].select { |line| line["side"] == side }.sum { |line| line["amount"] } }
  end

  def account(code) = book.accounts.find_by!(code: code)

  def save_balances(by_code)
    assert OpeningBalances.new(book).save(by_code.to_h { |code, amount| [ account(code).id.to_s, amount ] })
    book.reload
  end
end
