# frozen_string_literal: true

class FiscalYear < ApplicationRecord
  include CausesLedgerChanges

  belongs_to :book
  has_one :salary_income, dependent: :destroy
  has_many :revenues, dependent: :destroy
  has_many :expenses, dependent: :destroy
  has_many :deductions, dependent: :destroy
  has_many :journal_entries, dependent: :destroy

  # How the year's return is filed, which with the year decides its 青色申告特別控除
  # (TaxRules: blue_deductions). 記帳方式 and 提出方法 only matter for 青色申告.
  enum :bookkeeping, { double_entry: 0, simplified: 1 }, prefix: :bookkeeping, default: :double_entry
  enum :submission, { e_tax: 0, paper: 1 }, prefix: :submitted_by, default: :e_tax

  # How the year's 消費税 is settled. nil until the owner says: the app then works it out by the
  # cheapest method the year allows, and asks. 簡易課税 needs the 事業区分 (第一種〜第六種事業).
  enum :consumption_tax_method, { exempt: 0, standard: 1, simplified: 2, twenty_percent: 3, thirty_percent: 4 },
       prefix: :consumption_tax
  BUSINESS_CLASSES = TaxRules::DEEMED_PURCHASE_RATES.keys.freeze

  # Each method and 事業区分 as the glossary names it.
  CONSUMPTION_TAX_METHOD_TERMS = {
    exempt: :tax_exempt_business, standard: :standard_taxation, simplified: :simplified_taxation,
    twenty_percent: :twenty_percent_special, thirty_percent: :thirty_percent_special
  }.freeze
  BUSINESS_CLASS_TERMS = {
    1 => :first_class_business, 2 => :second_class_business, 3 => :third_class_business,
    4 => :fourth_class_business, 5 => :fifth_class_business, 6 => :sixth_class_business
  }.freeze

  # When this year's 消費税 becomes 租税公課 (税込経理方式): accrued at year-end as 未払金,
  # or in the following year, when it's paid.
  enum :consumption_tax_timing, { accrued: 0, when_paid: 1 }, prefix: :consumption_tax, default: :accrued

  validates :year, presence: true, uniqueness: { scope: :book_id }, numericality: { in: 2020..2099, only_integer: true }
  validates :blue_return, inclusion: { in: [ true, false ] }
  validates :consumption_tax_method, inclusion: { in: ->(fiscal_year) { fiscal_year.consumption_tax_methods.map(&:to_s) }, message: :not_this_year },
            allow_nil: true, if: :year
  validates :simplified_business_class, inclusion: { in: BUSINESS_CLASSES }, if: :consumption_tax_simplified?
  # Optional: the year's goal for #business_profit.
  validates :business_profit_target, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true

  before_validation { self.simplified_business_class = nil unless consumption_tax_simplified? }
  after_create :post_depreciation_of_earlier_assets
  after_create :post_collections_received_this_year
  after_create :take_opening_balances
  before_destroy :hand_opening_balances_on, prepend: true # before its journal entries go
  # First of all (prepended after the line above, so ahead of it): a year that holds records stays.
  before_destroy :keep_a_year_with_records, prepend: true
  after_save :sync_consumption_tax_entries
  after_destroy { JournalEntrySync.destroy(self) }

  # True for a year that has just become the book's earliest and so took over
  # the opening balances (開始仕訳) from the year that was.
  attr_reader :took_opening_balances

  # The book's first year, which is the one that has opening balances.
  def earliest? = book.fiscal_years.where(year: ...year).none?

  # A 個人事業主's accounting period is the calendar year.
  def self.current_year = Date.current.year

  # The three below are asked of one book's years: book.fiscal_years.home.
  def self.latest = order(year: :desc).first

  # Where the home page lands: this year, else the most recent earlier year, else the latest.
  def self.home
    find_by(year: current_year) || where(year: ...current_year).order(year: :desc).first || latest
  end

  # The year the create form suggests: this year until it exists, then the
  # most recent earlier year without a record.
  def self.suggested_new_year
    taken = pluck(:year)
    year = current_year
    year -= 1 while taken.include?(year)
    year
  end

  # New entries start on today's date in the current year, else on January 1st.
  def default_entry_date = year == self.class.current_year ? Date.current : Date.new(year, 1, 1)

  # The settings a year after this one starts with: this year's, except a 消費税 method
  # that year doesn't allow (the 2割特例 into 2027), which starts unset so the owner is asked.
  def settings_for(new_year)
    settings = slice(:blue_return, :bookkeeping, :submission, :consumption_tax_timing,
                     :consumption_tax_method, :simplified_business_class).symbolize_keys
    unless consumption_tax_method.nil? || consumption_tax_method.to_sym.in?(TaxRules.consumption_tax_methods(new_year))
      settings.merge!(consumption_tax_method: nil, simplified_business_class: nil)
    end
    settings
  end

  # Deadlines for this year's return that are still ahead, during the
  # January–March after the year ends. Empty at any other time.
  def open_filing_deadlines(today = Date.current)
    return {} unless today.year == year + 1

    TaxRules.filing_deadlines(year).select { |_tax, deadline| today <= deadline }
  end

  # "青色申告（控除 ¥650,000）" or "白色申告", for a badge.
  def filing_label
    return Freemon::Glossary.term(:white_return) unless blue?

    I18n.t("models.fiscal_year.filing_label", blue_return: Freemon::Glossary.term(:blue_return),
           amount: Freemon::Yen.format(blue_deduction_limit))
  end

  # The 青色申告特別控除 this year's settings allow, before it is limited to the income.
  def blue_deduction_limit
    return 0 unless blue?

    key = bookkeeping_simplified? ? :simplified : :"double_entry_#{submission}"
    TaxRules.national(year).fetch(:blue_deductions).fetch(key)
  end

  def self.consumption_tax_method_label(method) = Freemon::Glossary.term(CONSUMPTION_TAX_METHOD_TERMS.fetch(method.to_sym))

  # "第五種事業（サービス業等）・みなし仕入率 50%".
  def self.business_class_label(business_class)
    I18n.t("models.fiscal_year.business_class_label",
           category: Freemon::Glossary.term(BUSINESS_CLASS_TERMS.fetch(business_class)),
           description: I18n.t("models.fiscal_year.business_classes.class_#{business_class}"),
           deemed_purchase_rate: Freemon::Glossary.term(:deemed_purchase_rate),
           rate: TaxRules::DEEMED_PURCHASE_RATES.fetch(business_class))
  end

  # The 消費税 methods this year allows (TaxRules), in the order the settings list them.
  def consumption_tax_methods = year ? TaxRules.consumption_tax_methods(year) : []

  # The year's 消費税 method hasn't been chosen yet.
  def consumption_tax_unset? = consumption_tax_method.nil?

  def total_revenue
    revenues.sum(:amount)
  end

  # 源泉徴収税額 clients withheld from this year's sales: income tax already paid.
  def revenue_withholding_tax = revenues.sum(:withholding_tax)

  def blue? = blue_return
  def white? = !blue_return

  # Business expenses deductible this year (家事按分後): what was paid this year, except that
  # lump-sum and depreciated assets count only this year's share, wherever they were bought.
  def total_expenses
    expenses.written_off_when_paid.sum("amount * business_ratio / 100") + depreciation_total
  end

  # This year's share of lump-sum and depreciated assets (家事按分後), including earlier years' purchases.
  def depreciation_total = depreciable_assets.sum { |asset| asset.deduction_for(year) }

  # Lump-sum and depreciated assets with a share in this year, bought this year or before.
  def depreciable_assets
    book.expenses.depreciable.where(date: ..Date.new(year, 12, 31)).order(:date, :id).select { |asset| asset.write_off_schedule.key?(year) }
  end

  # The rows of this year's 減価償却費の計算: lump-sum and depreciated assets with a share this
  # year, plus this year's 少額減価償却資産の特例 purchases.
  def depreciation_table_assets
    (depreciable_assets + expenses.small_asset_special.to_a).sort_by { |asset| [ asset.date, asset.id ] }
  end

  # This year's purchases under the 少額減価償却資産の特例, which allows ¥3,000,000 a year.
  def small_asset_special_total(except: nil)
    expenses.small_asset_special.where.not(id: except&.id).sum(:amount)
  end

  # The 消費税 this year's sales and purchases give rise to (cheapest method, as on the reserve page).
  def consumption_tax_payable = ConsumptionTaxCalculator.new(self).calculate[:payable]

  # 消費税 deductible this year as 租税公課: this year's own when accrued, plus last year's
  # when that year expenses it on payment. Each year's tax is deducted exactly once.
  def consumption_tax_expense
    (consumption_tax_accrued? ? consumption_tax_payable : 0) + consumption_tax_carried_in
  end

  # Last year's 消費税, when it's expensed this year on payment.
  def consumption_tax_carried_in
    previous = previous_year
    previous&.consumption_tax_when_paid? ? previous.consumption_tax_payable : 0
  end

  # The neighbouring years of the same book.
  def previous_year = book.fiscal_years.find_by(year: year - 1)

  def following_year = book.fiscal_years.find_by(year: year + 1)

  # 売上 − 経費（按分後）, before 消費税（租税公課）and 青色申告特別控除. Negative in a loss.
  # The dashboard's figure; the tax calculation takes #consumption_tax_expense off as well.
  def business_profit = total_revenue - total_expenses

  # How far #business_profit is towards the target, as a whole percent rounded down
  # (so 100 means reached). 0 in a loss; nil without a target.
  def business_profit_progress(profit = business_profit)
    [ profit, 0 ].max * 100 / business_profit_target if business_profit_target
  end

  # An expense, a sale or a manual journal entry: what its owner entered and the books must keep.
  def has_records? = expenses.exists? || revenues.exists? || journal_entries.where(source_type: nil).exists?

  def total_deductions_amount
    deductions.sum(:amount)
  end

  private

  # Reposts the 消費税 entries of this year and of last year (whose payment lands in this one).
  def sync_consumption_tax_entries
    return unless book.accounts.exists?

    [ previous_year, self ].compact.each { |fiscal_year| JournalEntrySync.sync(fiscal_year) }
  end

  # Sales of other years that were paid in this one: their collection has been
  # waiting for this year to exist.
  def post_collections_received_this_year
    return unless book.accounts.exists?

    book.revenues.where(received_on: Date.new(year).all_year).where.not(fiscal_year_id: id).find_each { |revenue| JournalEntrySync.sync(revenue) }
  end

  def take_opening_balances
    @took_opening_balances = OpeningBalances.new(book).follow_earliest_year
  end

  # A year's books are kept for seven years, so one that has an expense, a sale
  # or a manual entry can't be deleted (docs/yuryo_denshi_choubo.md, step 2b).
  # One that has only what the app posted by itself (earlier assets'
  # depreciation, other years' collections, last year's 消費税 payment) can:
  # those entries go, each leaving its last version in the history.
  def keep_a_year_with_records
    return unless has_records?

    errors.add(:base, :has_records)
    throw :abort
  end

  # The opening entry belongs to the earliest year; when that year is deleted
  # the next one takes it rather than losing what was typed in.
  def hand_opening_balances_on
    entry = book.opening_entry
    return unless entry&.fiscal_year_id == id

    heir = book.fiscal_years.where.not(id: id).order(:year).first
    entry.update!(fiscal_year: heir, date: Date.new(heir.year, 1, 1)) if heir
  end

  # A year created after assets were bought picks up its share of their depreciation.
  def post_depreciation_of_earlier_assets
    return unless book.accounts.exists?

    book.expenses.depreciable.where(date: ...Date.new(year, 1, 1)).find_each { |asset| JournalEntrySync.sync(asset) }
  end
end
