# frozen_string_literal: true

class Revenue < ApplicationRecord
  belongs_to :fiscal_year
  has_one :journal_entry, as: :source, dependent: :destroy
  has_many_attached :invoices
  # The 請求書 it was registered from, which can be registered again once this is deleted.
  has_one :document, dependent: :nullify

  after_save :sync_journal_entry
  after_destroy :destroy_journal_entry

  validates :client_name, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0, only_integer: true }
  validates :date, presence: true

  # Extract consumption tax from tax-included amount
  def consumption_tax_component
    amount * 10 / 110
  end

  # 複製 dates its copy a month later; a month-end date stays at month-end (9/30 → 10/31).
  def next_month_date = date == date.end_of_month ? date.next_month.end_of_month : date.next_month

  # The fiscal year the copy belongs in, or nil until that year has been started.
  def next_month_fiscal_year
    year = next_month_date.year
    year == fiscal_year.year ? fiscal_year : FiscalYear.find_by(year:)
  end

  private

  def sync_journal_entry
    return unless Account.any?

    JournalEntrySync.sync(self)
    JournalEntrySync.sync(fiscal_year) # its 消費税 follows sales and purchases
  end

  def destroy_journal_entry
    JournalEntrySync.destroy(self)
    JournalEntrySync.sync(fiscal_year) if Account.any? && !destroyed_by_association
  end
end
