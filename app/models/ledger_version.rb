# frozen_string_literal: true

# One row of the history (LedgerHistory): a record of the books as it was
# when it was created, corrected or deleted. Rows are only ever added, by
# LedgerHistory; the database refuses anything else (Freemon::LedgerGuard).
class LedgerVersion < ApplicationRecord
  belongs_to :book

  scope :of, ->(record_type, record_number) { where(record_type: record_type, record_number: record_number).order(:version) }
  scope :of_entries, -> { where(record_type: LedgerHistory::JOURNAL_ENTRY) }
  scope :of_accounts, -> { where(record_type: LedgerHistory::ACCOUNT) }
  # Each record's last version.
  scope :latest, lambda {
    where(<<~SQL.squish)
      ledger_versions.version = (SELECT MAX(newer.version) FROM ledger_versions newer
        WHERE newer.book_id = ledger_versions.book_id AND newer.record_type = ledger_versions.record_type
          AND newer.record_number = ledger_versions.record_number)
    SQL
  }

  def readonly? = persisted?

  def deleted? = event == "deleted"
end
