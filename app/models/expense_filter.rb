# frozen_string_literal: true

# 経費一覧's search, filters and sorting: one year's expenses and the request's
# params in, the matching rows out. Everything it reads from the params is
# checked against a list, and a value that isn't on it is dropped as if it
# had never been sent, so a stale or made-up link still shows a list.
#
#   q                    text in the description or the 支払先, ignoring case and full/half width
#   month                1–12, of the expense's own date
#   date_from / date_to  on the expense's date, inclusive, either one alone; given
#                        either, month is dropped, so the two never disagree
#   category             one of Expense::CATEGORY_ORDER
#   payment_account_id   one of #payment_sources, or "none" (no 支払元 recorded)
#   amount_min / _max    on Expense#amount, inclusive
#   needs                receipt / no_invoice / asset_check: what the list flags
#   sort, dir            date (default) or amount; desc (default) or asc
#
# The book is handed in (it never reads Current), and is only asked for the
# accounts a 支払元 can be.
class ExpenseFilter
  FILTERS = %i[q month date_from date_to category payment_account_id amount_min amount_max needs].freeze
  KEYS = [ *FILTERS, :sort, :dir ].freeze
  # needs => the scope of Expense that finds them.
  NEEDS = { "receipt" => :receipt_missing, "no_invoice" => :no_invoice, "asset_check" => :asset_check }.freeze
  SORTS = %w[date amount].freeze
  DIRECTIONS = %w[desc asc].freeze
  NONE = "none"
  Q_LIMIT = 100

  attr_reader(*KEYS)

  def initialize(expenses, params, book:)
    @expenses = expenses
    @book = book
    @q = text(params, :q)&.first(Q_LIMIT)
    @date_from = date(params, :date_from)
    @date_to = date(params, :date_to)
    @month = number(params, :month)&.then { |month| month if month.between?(1, 12) } unless date_range?
    @category = text(params, :category).presence_in(Expense::CATEGORY_ORDER)
    @payment_account_id = payment_source(text(params, :payment_account_id))
    @amount_min = number(params, :amount_min)
    @amount_max = number(params, :amount_max)
    @needs = text(params, :needs).presence_in(NEEDS.keys)
    @sort = text(params, :sort).presence_in(SORTS) || SORTS.first
    @dir = text(params, :dir).presence_in(DIRECTIONS) || DIRECTIONS.first
  end

  # The matching expenses, in order (an Array: the page needs every row for its totals).
  def results
    @results ||= begin
      rows = narrowed.order(sort => dir, id: dir).to_a
      wanted = q && self.class.fold(q)
      wanted ? rows.select { |expense| [ expense.description, expense.payee ].any? { |text| self.class.fold(text).include?(wanted) } } : rows
    end
  end

  # Is the list narrowed? Sorting alone doesn't count.
  def active? = FILTERS.any? { |key| public_send(key) }

  def amount_range? = !!(amount_min || amount_max)

  def date_range? = !!(date_from || date_to)

  # What a link back to this list carries: only what was understood, without the defaults.
  def to_params
    FILTERS.to_h { |key| [ key, public_send(key) ] }.compact.transform_values { |value| value.is_a?(Date) ? value.iso8601 : value }
           .merge(sort_params)
  end

  # The same list sorted by `column`: the other way round when it already is.
  def sorted_by(column)
    direction = column == sort && dir == "desc" ? "asc" : "desc"
    to_params.except(:sort, :dir).merge(sort_params(column, direction))
  end

  # The whole year again, in the same order.
  def cleared = sort_params

  # [[label, account id], …]: 支払元 as the expense form offers it, then any
  # other account this year's expenses were paid from (a deleted bank
  # account's, or 現金 after the book stopped managing cash).
  def payment_sources
    @payment_sources ||= begin
      offered = @book.payment_source_choices(plain: false)
      used = @expenses.where.not(payment_account_id: nil).distinct.pluck(:payment_account_id) - offered.map(&:last)
      offered + @book.accounts.where(id: used).ordered.map { |account| [ account.label, account.id ] }
    end
  end

  # Whether to offer "no 支払元 recorded": where the form offers its blank
  # choice (a book without bank accounts), where an expense of this year has
  # none, and while the list is filtered by it.
  def none_offered?
    return @none_offered if defined?(@none_offered)

    @none_offered = payment_account_id == NONE || none_label.present? || @expenses.where(payment_account_id: nil).exists?
  end

  # What the expense form calls its blank 支払元 (the plain 普通預金) where it
  # offers one, so the list names the same thing the same way. nil in a book
  # with bank accounts, whose form has no such choice: the view has its own words.
  def none_label
    return @none_label if defined?(@none_label)

    @none_label = @book.payment_source_choices.find { |_label, id| id.nil? }&.first
  end

  # Text as it is compared: full-width and half-width forms alike, without case.
  def self.fold(string) = string.to_s.unicode_normalize(:nfkc).downcase

  private

  def narrowed
    scope = @expenses
    scope = scope.where("CAST(strftime('%m', expenses.date) AS INTEGER) = ?", month) if month
    scope = scope.where(date: date_from..date_to) if date_range? # the wrong way round, it finds nothing
    scope = scope.where(category: category) if category
    scope = scope.where(payment_account_id: payment_account_id == NONE ? nil : payment_account_id) if payment_account_id
    scope = scope.where(amount: amount_min..amount_max) if amount_range?
    scope = scope.public_send(NEEDS.fetch(needs)) if needs
    scope
  end

  def sort_params(column = sort, direction = dir)
    column == SORTS.first && direction == DIRECTIONS.first ? {} : { sort: column, dir: direction }
  end

  # A param as text, or nil: blank, or not a single value (q[]=…, q[a]=…).
  def text(params, key)
    value = params[key]
    return unless value.is_a?(String) || value.is_a?(Integer)

    value.to_s.unicode_normalize(:nfkc).strip.presence
  rescue ArgumentError, Encoding::CompatibilityError # bytes that aren't text
    nil
  end

  # A whole number of yen (or a month), however it was typed: "１２,０００", "¥12000".
  def number(params, key)
    digits = text(params, key)&.delete(",¥ ")
    digits.to_i if digits&.match?(/\A\d{1,12}\z/)
  end

  # A day as a date field sends it (2099-02-03; slashes too), or nil when there is no such day.
  def date(params, key)
    year, month, day = text(params, key)&.match(%r{\A(\d{4})[-/](\d{1,2})[-/](\d{1,2})\z})&.captures&.map(&:to_i)
    Date.new(year, month, day) if year && Date.valid_date?(year, month, day)
  end

  # An account's id only when it is one of the choices; "none" always.
  def payment_source(value)
    return NONE if value == NONE
    return unless value&.match?(/\A\d{1,18}\z/)

    value.to_i.presence_in(payment_sources.map(&:last))
  end
end
