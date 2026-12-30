# frozen_string_literal: true

class JournalEntry < ApplicationRecord
  belongs_to :fiscal_year
  delegate :book, to: :fiscal_year, allow_nil: true
  belongs_to :source, polymorphic: true, optional: true
  has_many :lines, class_name: "JournalEntryLine", dependent: :destroy

  accepts_nested_attributes_for :lines, allow_destroy: true, reject_if: :all_blank

  # 伝票番号: the entry's number in its book, given once and kept wherever the
  # entry moves. 入力日: when it was first recorded, by the database's clock
  # (empty for an entry from before the history). Neither is ever written again.
  attr_readonly :number, :entered_at

  LATE_AFTER_MONTHS = 2

  before_create :take_number
  # The history (LedgerHistory), after the lines above were saved with it.
  after_save { LedgerHistory.record(self) }
  after_destroy { LedgerHistory.record_deletion(self) }

  validates :date, presence: true
  validates :description, presence: true
  validate :has_lines
  validate :debits_equal_credits

  scope :chronological, -> { order(:date, :created_at) }
  # What validation refuses, looked for in what is already stored (freemon:verify_history counts them).
  scope :without_lines, -> { where("NOT EXISTS (SELECT 1 FROM journal_entry_lines WHERE journal_entry_lines.journal_entry_id = journal_entries.id)") }
  scope :unbalanced, lambda {
    where(<<~SQL.squish)
      (SELECT COALESCE(SUM(CASE journal_entry_lines.side WHEN 0 THEN journal_entry_lines.amount ELSE -journal_entry_lines.amount END), 0)
       FROM journal_entry_lines WHERE journal_entry_lines.journal_entry_id = journal_entries.id) <> 0
    SQL
  }

  def manual?
    source_type.nil?
  end

  # 入力日 as a date in Tokyo; none for an entry from before the history.
  def entered_on = entered_at&.in_time_zone&.to_date

  # Entered after the longest period the books may normally be written up in: two months from the entry's date.
  def entered_late? = entered_on.present? && entered_on > date >> LATE_AFTER_MONTHS

  # 相手方: the accounts on the other side of the entry from this line. One is named, several are 諸口.
  def counter_accounts(line) = lines.reject { |other| other.side == line.side }.map(&:account).uniq

  # The lines the entry will have once it is saved: one ticked 削除 on the form is on its way out.
  def remaining_lines = lines.reject(&:marked_for_destruction?)

  def total_debits
    remaining_lines.select(&:debit?).sum { |line| line.amount.to_i }
  end

  def total_credits
    remaining_lines.select(&:credit?).sum { |line| line.amount.to_i }
  end

  def debit_lines
    lines.select(&:debit?)
  end

  def credit_lines
    lines.select(&:credit?)
  end

  private

  # The book's next number. It is taken in this save's transaction, so a save
  # that fails gives it back, and it is asked of the database directly, so no
  # query cache can answer it twice.
  def take_number
    self.number = self.class.connection.exec_query(<<~SQL, "Next entry number", [ book.id ]).rows.first.first
      UPDATE books SET next_entry_number = next_entry_number + 1 WHERE id = ? RETURNING next_entry_number - 1
    SQL
  end

  def has_lines
    errors.add(:base, :no_lines) if remaining_lines.empty?
  end

  def debits_equal_credits
    errors.add(:base, :unbalanced) if remaining_lines.any? && total_debits != total_credits
  end
end
