# frozen_string_literal: true

class Views::FiscalYears::Journal < Views::Base
  def initialize(fiscal_year:, journal_entries:)
    @fiscal_year = fiscal_year
    @journal_entries = journal_entries
  end

  def view_template
    render PageHeader.new(title: t("common.year_title", year: @fiscal_year.year, title: term(:journal)), back_path: fiscal_year_path(@fiscal_year))

    if @journal_entries.any?
      render Card.new do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: th_classes) { t("common.date") }
              th(class: th_classes) { t(".description") }
              th(class: th_classes) { t(".debit_account") }
              th(class: "#{th_classes} text-right") { t(".debit_amount") }
              th(class: th_classes) { t(".credit_account") }
              th(class: "#{th_classes} text-right") { t(".credit_amount") }
            end
          end
          tbody(class: "divide-y divide-line") do
            @journal_entries.each do |je|
              render_entry(je)
            end
          end
        end
      end
    else
      render EmptyState.new(message: t(".empty"))
    end
  end

  private

  def render_entry(je)
    debits = je.debit_lines
    credits = je.credit_lines
    max = [ debits.size, credits.size ].max

    max.times do |i|
      tr(class: i == 0 ? "border-t-2 border-line-strong" : "") do
        td(class: td_classes) { i == 0 ? je.date.to_s : "" }
        # What the app wrote for a sale or an expense is Japanese in every language.
        td(class: td_classes, lang: ("ja" if i == 0 && !je.manual?)) { i == 0 ? je.description : "" }
        td(class: td_classes) { debits[i]&.account&.display_name || "" }
        td(class: "#{td_classes} text-right") { debits[i] ? yen(debits[i].amount) : "" }
        td(class: td_classes) { credits[i]&.account&.display_name || "" }
        td(class: "#{td_classes} text-right") { credits[i] ? yen(credits[i].amount) : "" }
      end
    end
  end


  def th_classes
    "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  end

  def td_classes
    "px-4 py-2 text-sm tabular-nums text-ink"
  end
end
