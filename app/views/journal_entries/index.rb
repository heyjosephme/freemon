# frozen_string_literal: true

class Views::JournalEntries::Index < Views::Base
  def initialize(fiscal_year:, filter:, identity:, corrected: Set.new, deleted: 0)
    @fiscal_year = fiscal_year
    @filter = filter # the year's entries, and what the search asked of them (JournalFilter)
    @journal_entries = filter.results
    @identity = identity # whose books, for the printed page
    @corrected = corrected # the 伝票番号 of the entries corrected since they were first recorded
    @deleted = deleted     # how many of the year's entries were deleted
  end

  def view_template
    render PrintHeading.new(identity: @identity, filter: @filter)
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: term(:journal)), back_path: fiscal_year_path(@fiscal_year)) do
      render PrintButton.new
      if @deleted.positive?
        a(href: deleted_journal_entries_path(year: @fiscal_year.year), class: "#{LINK} text-sm self-center whitespace-nowrap") { t(".deleted", count: @deleted) }
      end
      render Button.new(href: new_fiscal_year_journal_entry_path(@fiscal_year), size: :sm) { t(".add") }
    end

    render JournalSearch.new(filter: @filter, action: fiscal_year_journal_entries_path(@fiscal_year)) if @filter.total.positive?

    if @journal_entries.any?
      render Card.new do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: th_classes) { term(:entry_number) }
              th(class: th_classes) { t("common.date") }
              th(class: th_classes) { t(".description") }
              th(class: th_classes) { t(".debit_account") }
              th(class: "#{th_classes} text-right") { t(".debit_amount") }
              th(class: th_classes) { t(".credit_account") }
              th(class: "#{th_classes} text-right") { t(".credit_amount") }
              th(class: "#{th_classes} print:hidden") { "" }
            end
          end
          # A body per entry: paper breaks between entries, never inside one.
          @journal_entries.each do |je|
            tbody(class: "divide-y divide-line break-inside-avoid") { render_journal_entry(je) }
          end
        end
      end
    elsif @filter.active?
      render EmptyState.new(message: t(".none_found"))
    else
      render EmptyState.new(
        message: t(".empty"),
        action_text: t(".add_first"),
        action_path: new_fiscal_year_journal_entry_path(@fiscal_year)
      )
    end
  end

  private

  def render_journal_entry(je)
    debits = je.debit_lines
    credits = je.credit_lines
    max_lines = [ debits.size, credits.size ].max

    max_lines.times do |i|
      tr(id: ("entry-#{je.number}" if i == 0)) do
        if i == 0
          td(class: "#{td_classes} align-top", rowspan: max_lines > 1 ? max_lines : nil) do
            render EntryNumber.new(entry: je, corrected: @corrected.include?(je.number))
          end
          td(class: "#{td_classes} whitespace-nowrap", rowspan: max_lines > 1 ? max_lines : nil) { je.date.iso8601 }
          td(class: td_classes, rowspan: max_lines > 1 ? max_lines : nil) do
            if je.manual?
              plain je.description
            else
              # What the app wrote for a sale or an expense is Japanese in every language.
              span(lang: "ja") { je.description }
              span(class: "ml-1 text-xs text-subtle") { t(".automatic") }
            end
            # Who was paid, from the expense behind the entry: the 摘要 doesn't hold it.
            if (payee = @filter.payee_of(je))
              div(class: "text-xs text-muted") { payee }
            end
          end
        end

        debit = debits[i]
        credit = credits[i]

        # An account's name keeps room for itself beside a long 摘要, and an amount is never broken.
        td(class: "#{td_classes} min-w-32") { debit&.account&.display_name || "" }
        td(class: "#{td_classes} text-right whitespace-nowrap") { debit ? yen(debit.amount) : "" }
        td(class: "#{td_classes} min-w-32") { credit&.account&.display_name || "" }
        td(class: "#{td_classes} text-right whitespace-nowrap") { credit ? yen(credit.amount) : "" }

        if i == 0
          td(class: "#{td_classes} text-right print:hidden", rowspan: max_lines > 1 ? max_lines : nil) do
            if je.manual?
              a(href: edit_fiscal_year_journal_entry_path(@fiscal_year, je, @filter.to_params), class: "#{LINK} text-sm whitespace-nowrap") { t("common.edit") }
            end
          end
        end
      end
    end
  end


  def th_classes
    "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider print:px-2 print:py-1"
  end

  def td_classes
    "px-4 py-3 text-sm tabular-nums text-ink print:px-2 print:py-1"
  end
end
