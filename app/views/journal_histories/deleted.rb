# frozen_string_literal: true

# 削除された仕訳: the entries of a year that are no longer in the 仕訳帳, each
# leading to its history. The years are the history's own, so a year that was
# itself deleted is still here.
class Views::JournalHistories::Deleted < Views::Base
  def initialize(years:, year:, versions:, back_year:)
    @years = years
    @year = year
    @versions = versions
    @back_year = back_year # the book's year of that number, if it still has one
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: @back_year ? fiscal_year_journal_entries_path(@back_year) : root_path)

    return render(EmptyState.new(message: t(".empty"))) if @years.empty?

    render Card.new do
      form(action: deleted_journal_entries_path, method: "get", class: "flex gap-3 items-end", data: { controller: "auto-submit" }) do
        div do
          label(for: "year", class: LABEL) { t(".year") }
          select(name: "year", id: "year", class: "block #{INPUT}", data: { action: "change->auto-submit#submit" }) do
            @years.each { |year| option(value: year, selected: year == @year) { t("common.year", year: year) } }
          end
        end
        noscript { button(type: "submit", class: Button.classes(variant: :secondary, size: :sm)) { t(".show") } }
      end
    end

    div(class: "mt-6") do
      render Card.new do
        table(class: "min-w-full divide-y divide-line") do
          thead do
            tr do
              th(class: th_classes) { term(:entry_number) }
              th(class: th_classes) { t("common.date") }
              th(class: th_classes) { t(".description") }
              th(class: th_classes) { t(".deleted_at") }
              th(class: th_classes) { t(".why") }
            end
          end
          tbody(class: "divide-y divide-line") do
            @versions.each do |version|
              tr do
                td(class: td_classes) { a(href: journal_history_path(version.record_number), class: "#{LINK} font-medium") { version.record_number.to_s } }
                td(class: "#{td_classes} whitespace-nowrap") { version.content["date"] }
                td(class: td_classes) { version.content["description"] }
                td(class: "#{td_classes} whitespace-nowrap") { version.recorded_at.in_time_zone.strftime(LedgerVersions::STAMP) }
                td(class: td_classes) { render LedgerCause.new(version: version) }
              end
            end
          end
        end
      end
    end
  end

  private

  def th_classes = "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"

  def td_classes = "px-4 py-3 text-sm tabular-nums text-ink"
end
