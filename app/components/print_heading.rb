# frozen_string_literal: true

# What a printed page of the books says over its table and the screen
# doesn't need: whose books they are (the 屋号 and 氏名 of 事業者情報 when
# they are saved, otherwise the book's name; the book's name as well when the
# user has several), the day it was printed (the day the page was opened, in
# Tokyo), and what the list was searched by. The page's own heading and the
# account's name print as they are.
class Components::PrintHeading < Components::Base
  # `identity` is ApplicationController#print_identity; `filter` a JournalFilter, when the page has a search.
  def initialize(identity:, filter: nil)
    @identity = identity
    @filter = filter
  end

  def view_template
    div(class: "hidden print:block mb-4 text-sm text-ink", id: "print-heading") do
      div(class: "flex justify-between gap-4") do
        p(class: "font-medium") { @identity.names.join(" ") }
        p(class: "whitespace-nowrap") do
          plain t(".printed_on")
          plain " "
          plain Date.current.iso8601
        end
      end
      p { t(".book", name: @identity.book_name) } if @identity.book_name
      p { t(".conditions", conditions: conditions.join(t(".separator"))) } if @filter&.active?
    end
  end

  private

  def conditions
    [ (t(".dates", from: @filter.date_from&.iso8601, to: @filter.date_to&.iso8601) if @filter.date_range?),
      (t(".amounts", from: @filter.amount_min && yen(@filter.amount_min), to: @filter.amount_max && yen(@filter.amount_max)) if @filter.amount_range?),
      (t(".keyword", text: @filter.q) if @filter.q),
      ("#{term(:entry_number)} #{@filter.entry_number}" if @filter.entry_number) ].compact
  end
end
