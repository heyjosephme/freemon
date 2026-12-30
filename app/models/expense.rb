# frozen_string_literal: true

class Expense < ApplicationRecord
  include CausesLedgerChanges

  belongs_to :fiscal_year
  delegate :book, to: :fiscal_year, allow_nil: true
  # Set when it was recorded from a 定期経費, with the month it pays (the 1st).
  belongs_to :recurring_expense, optional: true
  # One entry, or for assets spread over years, one when bought plus one per year.
  has_many :journal_entries, as: :source, dependent: :destroy
  has_many_attached :receipts
  # 支払元: the journal account it was paid from (a bank account's own, 現金, or
  # 事業主借 for the owner's own money or private card). A business credit card
  # counts as its bank account on the day of the purchase. None means the
  # plain 普通預金, as every expense was posted before this existed.
  belongs_to :payment_account, class_name: "Account", optional: true

  after_save :sync_journal_entry
  after_destroy :destroy_journal_entry

  enum :category, {
    equipment: 0,       # 備品・器具
    office: 1,          # 家賃・事務所 (地代家賃)
    communication: 2,   # 通信費
    software: 3,        # ソフトウェア・サブスクリプション
    transportation: 4,  # 交通費
    books: 5,           # 書籍・学習
    other: 6,           # その他
    utilities: 7,       # 水道光熱費
    entertainment: 8    # 接待交際費
  }, default: :other

  # Where it was bought. Online purchases get an e-receipt by email, so only
  # in-person ones need a photo of the paper receipt.
  enum :purchase_channel, { in_person: 0, online: 1 }, default: :in_person

  # 経費 is deducted in the year it's paid; 設備・資産 follows its accounting method.
  enum :kind, { ordinary: 0, asset: 1 }, default: :ordinary

  # How an asset's cost becomes 必要経費 (amounts are tax-included, 税込経理):
  #   immediate_expense    under ¥100,000: in full when bought (少額の減価償却資産)
  #   lump_sum_3_year      ¥100,000 to under ¥200,000: a third a year for three years (一括償却資産)
  #   small_asset_special  ¥100,000 to under ¥400,000 (¥300,000 if bought before April 2026): in full
  #                        when bought; 青色申告 only, up to ¥3,000,000 of assets a year
  #                        (少額減価償却資産の特例, 措法28条の2)
  #   normal_depreciation  straight line over its useful life (定額法), the first year by month
  enum :accounting_method, { immediate_expense: 0, lump_sum_3_year: 1, small_asset_special: 2, normal_depreciation: 3 }

  # The thresholds are TaxRules'.

  # The categories in the order forms list them, which isn't the enum's.
  # Their labels, and those of the other choices, are in config/locales
  # (enums.expense.…).
  CATEGORY_ORDER = %w[equipment office utilities entertainment communication software transportation books other].freeze

  # Assets whose cost is spread over later years rather than deducted when bought.
  scope :depreciable, -> { asset.where(accounting_method: [ :lump_sum_3_year, :normal_depreciation ]) }
  # Assets declared for 償却資産税: tangible ones written off by the special measure or by
  # depreciation. Those under ¥100,000 expensed at once, 一括償却資産 and software are exempt.
  scope :fixed_asset_taxable, -> { asset.where(accounting_method: [ :small_asset_special, :normal_depreciation ]).where.not(category: :software) }
  scope :written_off_when_paid, -> { where(accounting_method: [ nil, :immediate_expense, :small_asset_special ]) }
  # What the expense list flags, each the same condition as the method beside it,
  # for counting and filtering (the dashboard's 要領収書, ExpenseFilter's `needs`).
  scope :receipt_missing, -> { in_person.where.missing(:receipts_attachments) } # receipt_missing?
  scope :no_invoice, -> { where(invoice_eligible: false) }                      # not nil: unset isn't flagged
  scope :asset_check, -> { ordinary.where(amount: TaxRules::IMMEDIATE_LIMIT.., recurring_expense_id: nil) } # asset_check?

  # 支払先: who was paid (a shop, a company), as typed. Not a 取引先 (those are
  # invoiced) and not 支払元 (where the money came from).
  PAYEE_LENGTH = 100
  normalizes :payee, with: ->(value) { value.gsub(/\A[[:space:]]+|[[:space:]]+\z/, "").presence }

  before_validation :settle_asset_fields

  validates :description, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0, only_integer: true }
  validates :category, presence: true
  validates :business_ratio, presence: true, numericality: { in: 1..100, only_integer: true }
  validates :date, presence: true
  validates :payee, length: { maximum: PAYEE_LENGTH }
  validate :accounting_method_fits, if: :asset?
  validates :recurring_month, uniqueness: { scope: :recurring_expense_id }, if: :recurring_expense_id?
  validate :recurring_expense_in_the_same_book, if: :recurring_expense
  validate :payment_account_in_the_same_book, if: :payment_account

  # Deductible amount after applying business use ratio (家事按分)
  def deductible_amount
    amount * business_ratio / 100
  end

  # Consumption tax deductible under 本則課税 (only if invoice eligible)
  def consumption_tax_deductible
    return 0 unless invoice_eligible?

    amount * TaxRules::STANDARD_RATE / (100 + TaxRules::STANDARD_RATE) * business_ratio / 100
  end

  # ¥100,000 or more: worth recording as 設備・資産 if it's equipment. Bills
  # recorded from a 定期経費 (rent, say) never are.
  def high_value?
    amount >= TaxRules::IMMEDIATE_LIMIT && recurring_expense_id.nil?
  end

  # The list's "10万円以上: 資産？": high in value and not recorded as 設備・資産 yet.
  def asset_check? = ordinary? && high_value?

  # A category as the interface names it. Outside Japanese it is followed by
  # the account it posts to, as that account is written on a tax form:
  # "Rent & office (地代家賃)". A category named after its account already is.
  def self.category_label(category)
    label = enum_label(:category, category)
    account = ChartOfAccounts::STANDARD_NAMES.fetch(JournalEntrySync::CATEGORY_ACCOUNT_MAP.fetch(category.to_s))
    I18n.locale == :ja || label.include?(account) ? label : Freemon::Glossary.with_original(label, account)
  end

  # [[label, key], …] for a select, in the order forms list them.
  def self.category_choices = CATEGORY_ORDER.map { |category| [ category_label(category), category ] }

  # A category's Japanese name, e.g. "備品・器具", whatever language is being read.
  def self.category_name(category) = I18n.t("enums.expense.category.#{category}", locale: :ja)

  def category_label = self.class.category_label(category)

  def purchase_channel_label = self.class.enum_label(:purchase_channel, purchase_channel)

  # Paid in person but no photo of the paper receipt attached yet.
  def receipt_missing?
    in_person? && !receipts.attached?
  end

  def depreciable? = lump_sum_3_year? || normal_depreciation?

  # The special measure's limit for this asset, by the day it was bought.
  def small_asset_limit = TaxRules.small_asset_limit(date)

  # A short note for lists, e.g. "資産・定額法4年".
  def asset_summary
    return unless asset?

    I18n.t("models.expense.asset_summary.#{accounting_method}", years: useful_life)
  end

  # The cost that becomes 必要経費 each year, before 家事按分: all of it in the
  # year it's paid, except for lump-sum and depreciated assets.
  def write_off_schedule
    return { date.year => amount } unless depreciable?

    lump_sum_3_year? ? lump_sum_schedule : straight_line_schedule
  end

  # This expense's 必要経費 for the given year, after 家事按分.
  def deduction_for(year) = write_off_schedule.fetch(year, 0) * business_ratio / 100

  # What it deducts in its own fiscal year, matching FiscalYear#total_expenses.
  def deduction_this_year = depreciable? ? deduction_for(fiscal_year.year) : deductible_amount

  # 定額法の償却率 in thousandths: 1/耐用年数 rounded up (4年 → 250, 3年 → 334).
  def depreciation_rate = (1000 + useful_life - 1) / useful_life

  # What's left on the books at the end of the year (未償却残高).
  def book_value_after(year) = amount - write_off_schedule.select { |y, _| y <= year }.values.sum

  # Months of straight-line depreciation in the year: from the month bought, then 12 a year.
  def months_in_service(year) = year == date.year ? 13 - date.month : 12

  private

  def recurring_expense_in_the_same_book
    errors.add(:recurring_expense, :other_book) if fiscal_year && recurring_expense.book_id != fiscal_year.book_id
  end

  # An expense is paid from its own book's accounts, whatever id a form sends.
  def payment_account_in_the_same_book
    return if fiscal_year && payment_account.book_id == fiscal_year.book_id && (payment_account.asset? || payment_account.liability?)

    errors.add(:payment_account, :other_book)
  end

  def settle_asset_fields
    if ordinary?
      self.accounting_method = nil
    elsif accounting_method.nil? && amount.present?
      self.accounting_method = suggested_accounting_method
    end
    # The special measure keeps a useful life too: 償却資産税 values the asset by it.
    self.useful_life = nil unless normal_depreciation? || small_asset_special?
  end

  def suggested_accounting_method
    if amount < TaxRules::IMMEDIATE_LIMIT then :immediate_expense
    elsif amount < small_asset_limit && fiscal_year&.blue? && amount <= small_asset_room then :small_asset_special
    elsif amount < TaxRules::LUMP_SUM_LIMIT then :lump_sum_3_year
    else :normal_depreciation
    end
  end

  # What's left this year under the special measure's ¥3,000,000 cap, not counting this expense.
  def small_asset_room
    TaxRules::SMALL_ASSET_ANNUAL_CAP - fiscal_year.small_asset_special_total(except: self)
  end

  def accounting_method_fits
    if accounting_method.nil?
      errors.add(:accounting_method, :blank)
      return
    end
    return if amount.blank?

    case accounting_method
    when "immediate_expense"
      errors.add(:accounting_method, :immediate_expense_limit) unless amount < TaxRules::IMMEDIATE_LIMIT
    when "lump_sum_3_year"
      errors.add(:accounting_method, :lump_sum_range) unless amount.in?(TaxRules::IMMEDIATE_LIMIT...TaxRules::LUMP_SUM_LIMIT)
    when "small_asset_special"
      if !amount.in?(TaxRules::IMMEDIATE_LIMIT...small_asset_limit)
        errors.add(:accounting_method, small_asset_limit < TaxRules::SMALL_ASSET_LIMIT ? :small_asset_range_before_raise : :small_asset_range)
      elsif !fiscal_year&.blue?
        errors.add(:accounting_method, :blue_return_only)
      elsif amount > small_asset_room
        errors.add(:accounting_method, :annual_cap, room: Freemon::Yen.format(small_asset_room))
      elsif useful_life.present? && !useful_life.between?(2, 50)
        errors.add(:useful_life, :out_of_range)
      end
    when "normal_depreciation"
      errors.add(:useful_life, :out_of_range) unless useful_life.to_i.between?(2, 50)
    end
  end

  def lump_sum_schedule
    third = amount / 3
    { date.year => third, date.year + 1 => third, date.year + 2 => amount - third * 2 }
  end

  # The first year counts months from the month it was bought; ¥1 stays on the books (備忘価額).
  def straight_line_schedule
    full_year = [ amount * depreciation_rate / 1000, 1 ].max
    charge = amount * depreciation_rate * (13 - date.month) / 12_000
    remaining = amount - 1
    year = date.year
    schedule = {}
    while remaining.positive?
      charge = charge.clamp(1, remaining)
      schedule[year] = charge
      remaining -= charge
      year += 1
      charge = full_year
    end
    schedule
  end

  def sync_journal_entry
    return unless book.accounts.exists?

    JournalEntrySync.sync(self)
    JournalEntrySync.sync(fiscal_year) # its 消費税 follows sales and purchases
  end

  def destroy_journal_entry
    JournalEntrySync.destroy(self)
    JournalEntrySync.sync(fiscal_year) if book.accounts.exists? && !destroyed_by_association
  end
end
