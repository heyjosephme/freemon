# frozen_string_literal: true

# 期首残高: what the business had and owed on January 1st of the book's
# earliest year, before the first entry the app knows about. They are kept as
# one journal entry (開始仕訳, `book.opening_entry`) on that day: each asset
# debited, each liability credited, and the difference to 元入金. Nothing else
# stores them, so the entry is the data and every later year's 貸借対照表
# carries it over like any other entry.
#
# Later years have nothing to enter. If an earlier year is created, the entry
# moves to it (#follow_earliest_year): the amounts are then read as that
# year's opening, which the owner is told to check.
class OpeningBalances
  DESCRIPTION = "開始仕訳（期首残高）"
  # 事業主貸 and 事業主借 are closed into 元入金 at every year end, so they never open with a balance.
  CLOSED_YEARLY = [ JournalEntrySync::OWNER_DRAWINGS, JournalEntrySync::OWNER_INVESTMENT ].freeze
  LIMIT = 999_999_999_999

  attr_reader :book, :invalid

  def initialize(book)
    @book = book
    @invalid = {} # account id => what was typed, for the ones that couldn't be read
  end

  # The year that has them: the book's earliest.
  def fiscal_year = @fiscal_year ||= book.fiscal_years.order(:year).first

  def date = Date.new(fiscal_year.year, 1, 1)

  # Every balance-sheet account of the book: each bank account's, 売掛金, 未払金 …
  # 現金 is among them only where the book manages cash, or already opens with some.
  def accounts
    @accounts ||= begin
      all = book.accounts.where(account_type: [ :asset, :liability ]).where.not(code: CLOSED_YEARLY).order(:account_type, :code).to_a
      cash = all.find { |account| account.code == JournalEntrySync::CASH }
      cash && !book.cash_managed? && !opens_with?(cash) ? all - [ cash ] : all
    end
  end

  def assets = accounts.select(&:asset?)

  def liabilities = accounts.select(&:liability?)

  # Account id => yen, for the accounts that have an opening balance.
  def amounts
    @amounts ||= (book.opening_entry&.lines || []).each_with_object({}) do |line, amounts|
      amounts[line.account_id] = line.amount if line.side == (line.account.asset? ? "debit" : "credit") && accounts.include?(line.account)
    end
  end

  def amount_for(account) = amounts.fetch(account.id, 0)

  def any? = amounts.values.any?(&:positive?)

  # 元入金: assets less liabilities. Computed, never typed.
  def capital = assets.sum { |account| amount_for(account) } - liabilities.sum { |account| amount_for(account) }

  # Replaces the opening entry with one for the amounts given ({account id =>
  # yen}, blank meaning none). False, with nothing changed, when one of them
  # isn't a whole number of yen.
  def save(input)
    typed = accounts.to_h { |account| [ account, input[account.id.to_s].to_s.strip ] }
    @invalid = typed.reject { |_account, text| text.empty? || (text.match?(/\A\d+\z/) && text.to_i <= LIMIT) }.transform_keys(&:id)
    @amounts = typed.to_h { |account, text| [ account.id, text.to_i ] }
    return false if @invalid.any?

    JournalEntry.transaction do
      book.opening_entry&.destroy!
      entry = JournalEntry.new(source: book, fiscal_year: fiscal_year, date: date, description: DESCRIPTION)
      accounts.each do |account|
        amount = amount_for(account)
        entry.lines.build(account: account, side: account.asset? ? :debit : :credit, amount: amount) if amount.positive?
      end
      entry.lines.build(account: capital_account, side: capital.positive? ? :credit : :debit, amount: capital.abs) unless capital.zero?
      entry.save! if entry.lines.any?
    end
    book.reload_opening_entry
    @amounts = nil
    true
  end

  # Moves the entry to the book's earliest year when that isn't where it is.
  # True when it moved.
  def follow_earliest_year
    entry = book.opening_entry
    return false if entry.nil? || fiscal_year.nil? || entry.fiscal_year_id == fiscal_year.id

    entry.update!(fiscal_year: fiscal_year, date: date)
    true
  end

  private

  def opens_with?(account) = (book.opening_entry&.lines || []).any? { |line| line.account_id == account.id }

  def capital_account = book.accounts.find_by!(code: JournalEntrySync::CAPITAL)
end
