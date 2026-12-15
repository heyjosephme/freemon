# frozen_string_literal: true

class Revenue < ApplicationRecord
  belongs_to :fiscal_year
  delegate :book, to: :fiscal_year, allow_nil: true
  has_one :journal_entry, as: :source, dependent: :destroy
  has_many_attached :invoices
  # The 請求書 it was registered from, which can be registered again once this is deleted.
  has_one :document, dependent: :nullify

  before_validation { self.withholding_tax ||= 0 } # a blank form field
  after_save :sync_journal_entry
  after_destroy :destroy_journal_entry

  validates :client_name, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0, only_integer: true }
  validates :date, presence: true
  # 源泉徴収税額: income tax the client withheld and pays to the tax office, so
  # it's part of the sale but never received.
  validates :withholding_tax, numericality: { greater_than_or_equal_to: 0, only_integer: true, message: :not_whole_yen }
  validate :withholding_within_amount

  # Extract consumption tax from tax-included amount
  def consumption_tax_component
    amount * TaxRules::STANDARD_RATE / (100 + TaxRules::STANDARD_RATE)
  end

  # What the client actually pays (実額).
  def received_amount = amount - withholding_tax

  # 複製 dates its copy a month later; a month-end date stays at month-end (9/30 → 10/31).
  def next_month_date = MonthShift.date(date)

  # The fiscal year the copy belongs in, or nil until that year has been started.
  def next_month_fiscal_year
    year = next_month_date.year
    year == fiscal_year.year ? fiscal_year : book.fiscal_years.find_by(year:)
  end

  private

  def withholding_within_amount
    return unless amount.is_a?(Integer) && withholding_tax.is_a?(Integer) && withholding_tax > amount

    errors.add(:withholding_tax, :more_than_amount)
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
