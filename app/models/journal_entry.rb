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

  before_create :take_number
  # The history (LedgerHistory), after the lines above were saved with it.
  after_save { LedgerHistory.record(self) }
  after_destroy { LedgerHistory.record_deletion(self) }

  validates :date, presence: true
  validates :description, presence: true
  validate :debits_equal_credits, if: -> { lines.any? }

  scope :chronological, -> { order(:date, :created_at) }

  def manual?
    source_type.nil?
  end

  def total_debits
    lines.select(&:debit?).sum(&:amount)
  end

  def total_credits
    lines.select(&:credit?).sum(&:amount)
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

  def debits_equal_credits
    if total_debits != total_credits
      errors.add(:base, :unbalanced)
    end
  end
end
