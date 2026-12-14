# frozen_string_literal: true

class JournalEntryLine < ApplicationRecord
  belongs_to :journal_entry
  belongs_to :account

  enum :side, { debit: 0, credit: 1 }

  validates :side, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0, only_integer: true }
  validate :account_in_the_same_book

  private

  # An entry posts to its own book's accounts, whatever id a form sends.
  def account_in_the_same_book
    return unless account && journal_entry&.fiscal_year
    return if account.book_id == journal_entry.fiscal_year.book_id

    errors.add(:account, "この帳簿の勘定科目を選んでください")
  end
end
