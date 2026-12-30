# frozen_string_literal: true

class Revenue < ApplicationRecord
  include CausesLedgerChanges

  belongs_to :fiscal_year
  delegate :book, to: :fiscal_year, allow_nil: true
  # The sale's entry, and once it has been received the collection's (JournalEntrySync).
  has_many :journal_entries, as: :source, dependent: :destroy
  # 入金先: the journal account the money came into (a bank account's own, or 現金).
  # None means the plain 普通預金.
  belongs_to :deposit_account, class_name: "Account", optional: true
  has_many_attached :invoices
  # The 請求書 it was registered from, which can be registered again once this is deleted.
  has_one :document, dependent: :nullify

  # 入金済み as a form sends it: a checkbox beside the date. Unticked clears the
  # date; ticked with no date means the day of the sale. Nil (anything that
  # isn't a form) leaves received_on as given.
  attribute :marked_received, :boolean

  # Sales the client hasn't paid yet, oldest first.
  scope :unreceived, -> { where(received_on: nil).order(:date, :id) }

  before_validation { self.withholding_tax ||= 0 } # a blank form field
  before_validation :settle_receipt
  after_save :sync_journal_entry
  after_destroy :destroy_journal_entry

  validates :client_name, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0, only_integer: true }
  validates :date, presence: true
  # 源泉徴収税額: income tax the client withheld and pays to the tax office, so
  # it's part of the sale but never received.
  validates :withholding_tax, numericality: { greater_than_or_equal_to: 0, only_integer: true, message: :not_whole_yen }
  validate :withholding_within_amount
  validate :received_after_the_sale
  validate :deposit_account_in_the_same_book, if: :deposit_account

  # Extract consumption tax from tax-included amount
  def consumption_tax_component
    amount * TaxRules::STANDARD_RATE / (100 + TaxRules::STANDARD_RATE)
  end

  # What the client actually pays (実額).
  def received_amount = amount - withholding_tax

  def received? = received_on.present?

  # The sale's own entry (売掛金 / 売上高), the first posted.
  def journal_entry = journal_entries.min_by(&:id)

  # Still unpaid after the 支払期限 of the 請求書 it was registered from.
  def overdue?(today = Date.current) = !received? && document&.due_on.present? && document.due_on < today

  # 入金済みにする: received today (never before the sale itself), into the
  # account it already names or the book's default.
  def receive!(on: Date.current)
    update!(received_on: [ on, date ].max, deposit_account: deposit_account || book.default_deposit_account)
  end

  # 複製 dates its copy a month later; a month-end date stays at month-end (9/30 → 10/31).
  def next_month_date = MonthShift.date(date)

  # The fiscal year the copy belongs in, or nil until that year has been started.
  def next_month_fiscal_year
    year = next_month_date.year
    year == fiscal_year.year ? fiscal_year : book.fiscal_years.find_by(year:)
  end

  private

  def settle_receipt
    case marked_received
    when false then self.received_on = nil
    when true then self.received_on ||= date
    end
  end

  # A payment before the sale would be 前受金, which the books don't model.
  def received_after_the_sale
    errors.add(:received_on, :before_sale) if received_on && date && received_on < date
  end

  # A sale is received into its own book's accounts, whatever id a form sends.
  def deposit_account_in_the_same_book
    errors.add(:deposit_account, :other_book) unless fiscal_year && deposit_account.book_id == fiscal_year.book_id && deposit_account.asset?
  end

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
