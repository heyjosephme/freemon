# frozen_string_literal: true

# The history behind the 仕訳帳 (LedgerHistory), read-only: one entry's
# versions by its 伝票番号, and the entries that were deleted. Both are the
# book's, not a year's: an entry's number stays with it when it moves year,
# and what was in a year is still here after the year was deleted.
class JournalHistoriesController < ApplicationController
  include ShowsLedgerHistory

  def show
    versions = Current.book.ledger_versions.of(LedgerHistory::JOURNAL_ENTRY, params[:number]).newest_first
    history = history_of(versions)
    raise ActiveRecord::RecordNotFound unless history.any? # no such number in this book

    entry = Current.book.journal_entries.includes(:fiscal_year, lines: :account).find_by(number: params[:number])
    render Views::JournalHistories::Show.new(number: params[:number].to_i, entry: entry, latest: versions.first, history: history)
  end

  # 削除された仕訳 of one year. The years to choose from are those the history has deleted entries
  # in, which may no longer be years of the book.
  def deleted
    deletions = Current.book.ledger_versions.deletions
    years = deletions.distinct.pluck(Arel.sql("json_extract(ledger_versions.content, '$.year')")).compact.sort.reverse
    year = years.find { |candidate| candidate.to_s == params[:year].to_s } || years.first
    versions = year ? deletions.in_year(year).order(Arel.sql("json_extract(ledger_versions.content, '$.date')"), :record_number).to_a : []
    render Views::JournalHistories::Deleted.new(
      years: years, year: year, versions: versions, back_year: Current.book.fiscal_years.find_by(year: year || params[:year])
    )
  end
end
