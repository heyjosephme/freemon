# frozen_string_literal: true

# The search of the 仕訳帳 and the 総勘定元帳: a year's entries and the
# request's params in, the entries that match out. Like ExpenseFilter,
# everything it reads is checked, and a value that makes no sense is dropped
# as if it had never been sent.
#
#   q                    text in the 摘要, or in the 支払先 of the expense an entry was made from,
#                        ignoring case and full/half width
#   date_from / date_to  on the entry's date, inclusive, either one alone
#   amount_min / _max    inclusive: an entry matches when one of its lines does. With an
#                        account (the 総勘定元帳), only that account's lines count
#   entry_number         an entry's 伝票番号, exactly
#
# The entries are handed in already loaded (the books show the whole year,
# and the 総勘定元帳 needs every row for its running balance), with their
# lines; `payees` is { expense id => 支払先 } for the entries made from
# expenses (JournalFilter.payees). It never reads Current.
class JournalFilter
  include FilterParams

  FILTERS = %i[q date_from date_to amount_min amount_max entry_number].freeze
  Q_LIMIT = 100

  attr_reader(*FILTERS, :account)

  # { expense id => 支払先 } for the entries that were made from an expense that names one. One query.
  def self.payees(book, entries)
    ids = entries.filter_map { |entry| entry.source_id if entry.source_type == "Expense" }.uniq
    ids.empty? ? {} : book.expenses.where(id: ids).where.not(payee: nil).pluck(:id, :payee).to_h
  end

  def initialize(entries, params, payees: {}, account: nil)
    @entries = entries
    @payees = payees
    @account = account
    @q = text(params, :q)&.first(Q_LIMIT)
    @date_from = date(params, :date_from)
    @date_to = date(params, :date_to)
    @amount_min = number(params, :amount_min)
    @amount_max = number(params, :amount_max)
    @entry_number = number(params, :entry_number)
  end

  # The matching entries, in the order they were given.
  def results = @results ||= active? ? @entries.select { |entry| matches?(entry) } : @entries

  # How many entries there are to search.
  def total = @entries.size

  def active? = FILTERS.any? { |key| public_send(key) }

  def date_range? = !!(date_from || date_to)

  def amount_range? = !!(amount_min || amount_max)

  # What a link back to the list carries: only what was understood.
  def to_params
    FILTERS.to_h { |key| [ key, public_send(key) ] }.compact.transform_values { |value| value.is_a?(Date) ? value.iso8601 : value }
  end

  # 支払先 of the expense the entry was made from, if it names one. Never part of the 摘要.
  def payee_of(entry) = (@payees[entry.source_id] if entry.source_type == "Expense")

  def matches?(entry)
    return false if entry_number && entry.number != entry_number
    return false if date_range? && !in_dates?(entry.date) # the wrong way round, it finds nothing
    return false if q && [ entry.description, payee_of(entry) ].none? { |text| FilterParams.fold(text).include?(FilterParams.fold(q)) }

    !amount_range? || counted_lines(entry).any? { |line| in_amounts?(line) }
  end

  # Of a matching entry's lines, those a list filtered by amount shows: all of them unless it is.
  def shows?(line) = !amount_range? || in_amounts?(line)

  private

  # The lines an amount is looked for in: the account's own in the 総勘定元帳, every line in the 仕訳帳.
  def counted_lines(entry) = account ? entry.lines.select { |line| line.account_id == account.id } : entry.lines

  def in_dates?(day) = (date_from.nil? || day >= date_from) && (date_to.nil? || day <= date_to)

  def in_amounts?(line) = (amount_min.nil? || line.amount >= amount_min) && (amount_max.nil? || line.amount <= amount_max)
end
