# frozen_string_literal: true

# 定期経費: a bill that comes back on the same day every month, every two months
# or every year (家賃, 通信費, 水道光熱費), kept as a template for the expenses
# recorded from it. A blank amount means the bill varies and is typed in each time.
#
# Nothing posts by itself: the dashboard lists each bill that's due and neither
# recorded nor skipped, and recording one saves an ordinary expense in that
# month's fiscal year. Editing a template leaves recorded expenses alone.
class RecurringExpense < ApplicationRecord
  # How often a bill comes back, in months, with the name each has in
  # config/locales (enums.recurring_expense.interval.…).
  INTERVALS = { 1 => :monthly, 2 => :bimonthly, 12 => :yearly }.freeze

  # One payment that's due: the template and the date it falls on.
  Bill = Data.define(:recurring_expense, :date) do
    def month = date.beginning_of_month
  end

  belongs_to :book
  has_many :expenses
  # 支払元 of the bills recorded from it (see Expense). None: the book's default at the time.
  belongs_to :payment_account, class_name: "Account", optional: true

  enum :category, Expense.categories, default: :other
  # Bills come by bank transfer, card or e-mail, without a paper receipt to photograph.
  enum :purchase_channel, Expense.purchase_channels, default: :online

  # 支払先, copied to each expense recorded from it (see Expense).
  normalizes :payee, with: ->(value) { value.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "").presence }
  validates :payee, length: { maximum: Expense::PAYEE_LENGTH }

  before_validation :tidy_skipped_months
  before_destroy :unlink_expenses

  validates :description, presence: true
  validates :amount, allow_nil: true, numericality: { greater_than: 0, only_integer: true, message: :not_whole_yen }
  validates :business_ratio, numericality: { in: 1..100, only_integer: true, message: :out_of_range }
  validates :interval_months, inclusion: { in: INTERVALS.keys }
  validates :starts_on, presence: true
  validate :ends_after_it_starts
  validate :payment_account_in_the_same_book, if: :payment_account

  # Every template's bills due in the year up to the end of this month that are
  # neither recorded nor skipped, oldest first. Asked of one book's templates:
  # book.recurring_expenses.pending_in(year).
  def self.pending_in(year, through: Date.current.end_of_month)
    all.flat_map { |template| template.pending_in(year, through:) }.sort_by { |bill| [ bill.date, bill.recurring_expense.description ] }
  end

  # 定期経費にする: a template copied from an expense. It's first due on the expense's
  # day of the month, after both the expense and today, so months already entered by
  # hand don't come up as missing.
  def self.from_expense(expense, today: Date.current)
    months = 1
    months += 1 while (expense.date >> months) < today
    new(expense.slice(:description, :payee, :category, :amount, :business_ratio, :invoice_eligible, :purchase_channel, :payment_account)
               .merge(book: expense.book, starts_on: expense.date >> months))
  end

  def pending_in(year, through: Date.current.end_of_month)
    recorded = expenses.where(recurring_month: Date.new(year).all_year).pluck(:recurring_month)
    dates_in(year)
      .select { |date| date <= through }
      .reject { |date| recorded.include?(date.beginning_of_month) || skipped?(date) }
      .map { |date| Bill.new(self, date) }
  end

  # Its payment dates in the year: starts_on, then every interval_months months on
  # the same day (the month's last day when it's shorter), up to ends_on.
  def dates_in(year)
    last = [ Date.new(year, 12, 31), ends_on ].compact.min
    payment_dates.take_while { |date| date <= last }.select { |date| date.year == year }.to_a
  end

  # The payment date in the given month, or nil when nothing is due then.
  def date_in(month) = dates_in(month.year).find { |date| date.beginning_of_month == month.beginning_of_month }

  # The month's bill as a new expense in its fiscal year, in this template's book: this template's details, the
  # payment date, and the amount (the template's own unless given). Nil when nothing's due.
  def expense_for(month, amount: self.amount)
    date = date_in(month) or return

    book.fiscal_years.find_by!(year: date.year).expenses.build(
      description:, payee:, category:, business_ratio:, invoice_eligible:, purchase_channel:, amount:, date:,
      recurring_expense: self, recurring_month: date.beginning_of_month,
      payment_account: payment_account || book.default_payment_account
    )
  end

  def skipped?(date) = skipped_months.include?(date.beginning_of_month.iso8601)

  def skip!(month) = update!(skipped_months: skipped_months + [ month.beginning_of_month.iso8601 ])

  def fixed_amount? = amount.present?

  def ended? = ends_on.present? && ends_on < Date.current

  # "毎月27日", "2か月ごと（偶数月）10日", "毎年4月1日". A schedule that starts on
  # the 31st falls on the last day of every month.
  def schedule_label
    day = starts_on.day == 31 ? I18n.t("models.recurring_expense.schedule.last_day") : I18n.t("models.recurring_expense.schedule.day", day: starts_on.day)
    case interval_months
    when 1 then I18n.t("models.recurring_expense.schedule.monthly", day:)
    when 2 then I18n.t("models.recurring_expense.schedule.bimonthly_#{starts_on.month.even? ? "even" : "odd"}", day:)
    else I18n.t("models.recurring_expense.schedule.yearly", month: I18n.l(starts_on, format: :month_name), day:)
    end
  end

  # "2026年4月〜", or "2026年4月〜2027年3月" once it has an end.
  def period_label
    from, to = [ starts_on, ends_on ].map { |date| date && I18n.l(date, format: :year_month) }
    to ? I18n.t("models.recurring_expense.period.closed", from:, to:) : I18n.t("models.recurring_expense.period.open", from:)
  end

  # [[label, months], …] for the form.
  def self.interval_choices = INTERVALS.map { |months, name| [ I18n.t("enums.recurring_expense.interval.#{name}"), months ] }

  private

  def payment_dates = Enumerator.produce(0) { |months| months + interval_months }.lazy.map { |months| starts_on >> months }

  # The 1st of each month as an ISO date, sorted, dropping blanks and anything that isn't a date.
  def tidy_skipped_months
    self.skipped_months = Array(skipped_months).filter_map { |value| first_of_month(value) }.uniq.sort
  end

  def first_of_month(value)
    Date.iso8601(value.to_s).beginning_of_month.iso8601
  rescue Date::Error
    nil
  end

  def payment_account_in_the_same_book
    return if payment_account.book_id == book_id && (payment_account.asset? || payment_account.liability?)

    errors.add(:payment_account, :other_book)
  end

  def ends_after_it_starts
    errors.add(:ends_on, :before_start) if starts_on && ends_on && ends_on < starts_on
  end

  # Recorded expenses stay; they just stop pointing here.
  def unlink_expenses
    expenses.update_all(recurring_expense_id: nil, recurring_month: nil)
  end
end
