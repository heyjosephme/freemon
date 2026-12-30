# frozen_string_literal: true

# One entry's history, by its 伝票番号: every version behind what the 仕訳帳
# shows now, or showed before the entry was deleted. Read-only.
class Views::JournalHistories::Show < Views::Base
  def initialize(number:, entry:, latest:, history:)
    @number = number
    @entry = entry     # nil once the entry is deleted
    @latest = latest   # its last version
    @history = history
  end

  def view_template
    render PageHeader.new(title: t(".title", number: @number), back_path: back_path)

    render Card.new do
      dl(class: "grid grid-cols-1 sm:grid-cols-2 gap-x-8 gap-y-2 text-sm") do
        # A number means another entry in another book, so say which book this is.
        fact(t(".book")) { @history.book.name } if @history.several_books
        if @entry
          fact(t("common.date")) { @entry.date.iso8601 }
          fact(t(".description")) { span(lang: ("ja" unless @entry.manual?)) { @entry.description } }
          fact(term(:date_entered)) { @entry.entered_on&.iso8601 || t(".before_history") }
          fact(term(:journal)) do
            a(href: fiscal_year_journal_entries_path(@entry.fiscal_year, anchor: "entry-#{@number}"), class: LINK) do
              t(".see_in_journal", year: @entry.fiscal_year.year)
            end
          end
        else
          fact(t("common.date")) { @latest.content["date"] }
          fact(t(".description")) { @latest.content["description"] }
          fact(t(".state")) { t(".deleted") }
        end
      end
    end

    div(class: "mt-6") do
      render LedgerVersions.new(history: @history, all_path: journal_history_path(@number, all: 1))
    end
  end

  private

  # Back to where the entry is: its year's 仕訳帳, or the deleted entries of the year it was in.
  def back_path
    @entry ? fiscal_year_journal_entries_path(@entry.fiscal_year) : deleted_journal_entries_path(year: @latest.content["year"])
  end

  def fact(label, &)
    div(class: "flex gap-3") do
      dt(class: "w-28 shrink-0 text-muted") { label }
      dd(class: "min-w-0 text-ink", &)
    end
  end
end
