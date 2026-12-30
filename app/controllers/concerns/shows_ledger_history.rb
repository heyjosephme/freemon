# frozen_string_literal: true

# For the pages that list a record's versions (an entry's, an account's): the
# latest first, a short list unless all are asked for, each with the version
# before it (to say what changed) and the record that caused it, where that
# record is still in the book.
module ShowsLedgerHistory
  SHORT = 20
  # What a cause can be linked to, by what the history calls it.
  CAUSES = { "Expense" => :expenses, "Revenue" => :revenues, "FiscalYear" => :fiscal_years, "BankAccount" => :bank_accounts }.freeze

  History = Data.define(:changes, :total, :causes, :book, :several_books) do
    def hidden = total - changes.size
    def any? = total.positive?
  end

  private

  # `versions` are one record's, newest first.
  def history_of(versions)
    total = versions.count
    shown = (params[:all].present? ? versions : versions.limit(SHORT + 1)).to_a # one more: the oldest shown needs the one before it
    shown_count = params[:all].present? ? shown.size : [ shown.size, SHORT ].min
    changes = shown.first(shown_count).each_with_index.map { |version, index| LedgerChange.new(version, shown[index + 1]) }
    History.new(changes: changes, total: total, causes: causes_of(shown.first(shown_count)), book: Current.book,
                several_books: navbar_books.size > 1)
  end

  # { ["Expense", 12] => the expense }, for the causes that still exist, in this book.
  def causes_of(versions)
    versions.select(&:trigger_id).group_by(&:trigger_type).slice(*CAUSES.keys).flat_map do |type, of_the_type|
      Current.book.public_send(CAUSES.fetch(type)).where(id: of_the_type.map(&:trigger_id).uniq).map { |record| [ [ type, record.id ], record ] }
    end.to_h
  end
end
