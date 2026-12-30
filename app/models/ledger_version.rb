# frozen_string_literal: true

# One row of the history (LedgerHistory): a record of the books as it was
# when it was created, corrected or deleted. Rows are only ever added, by
# LedgerHistory; the database refuses anything else (Freemon::LedgerGuard).
class LedgerVersion < ApplicationRecord
  belongs_to :book

  scope :of, ->(record_type, record_number) { where(record_type: record_type, record_number: record_number).order(:version) }
  scope :of_entries, -> { where(record_type: LedgerHistory::JOURNAL_ENTRY) }
  scope :of_accounts, -> { where(record_type: LedgerHistory::ACCOUNT) }
  scope :newest_first, -> { reorder(version: :desc) }
  # Entries that were deleted (a deletion is always a record's last version), and those of them that were in a year.
  scope :deletions, -> { of_entries.where(event: "deleted") }
  scope :in_year, ->(year) { where("json_extract(ledger_versions.content, '$.year') = ?", year.to_i) }

  # The numbers, among these, of the entries that have been corrected since they were first recorded.
  def self.corrected(numbers) = of_entries.where(record_number: numbers).where("version > 1").distinct.pluck(:record_number).to_set

  def baseline? = event == "baseline"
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
