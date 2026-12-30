# frozen_string_literal: true

# The search row of the 仕訳帳 and the 総勘定元帳 (JournalFilter): a plain GET
# form, so what was asked for is in the address and it works without
# JavaScript. `keep` are the other params of the page that a search must not
# lose (the 総勘定元帳's account).
class Components::JournalSearch < Components::Base
  def initialize(filter:, action:, keep: {})
    @filter = filter
    @action = action
    @keep = keep
  end

  def view_template
    form(action: @action, method: "get", class: "mb-4 space-y-2 print:hidden", id: "journal-search") do
      @keep.each { |name, value| input(type: "hidden", name: name.to_s, value: value) }
      div(class: "flex flex-wrap items-end gap-x-4 gap-y-2") do
        field("date_from", t(".date_from"), @filter.date_from&.iso8601, type: "date")
        span(class: "pb-2 text-sm text-muted") { t(".until") }
        field("date_to", t(".date_to"), @filter.date_to&.iso8601, type: "date")
        field("amount_min", t(".amount_min"), @filter.amount_min, type: "text", inputmode: "numeric", width: "w-28")
        span(class: "pb-2 text-sm text-muted") { t(".until") }
        field("amount_max", t(".amount_max"), @filter.amount_max, type: "text", inputmode: "numeric", width: "w-28")
      end
      div(class: "flex flex-wrap items-end gap-x-4 gap-y-2") do
        field("q", t(".keyword"), @filter.q, type: "search", width: "w-64", maxlength: JournalFilter::Q_LIMIT)
        field("entry_number", term(:entry_number), @filter.entry_number, type: "text", inputmode: "numeric", width: "w-24")
        button(type: "submit", class: Button.classes(variant: :secondary, size: :sm)) { t(".submit") }
        a(href: cleared_path, class: "#{LINK} pb-1 text-sm") { t(".clear") } if @filter.active?
      end
    end
    return unless @filter.active?

    p(class: "mb-4 text-sm text-muted", id: "journal-search-count") { t(".count", count: @filter.results.size, total: @filter.total) }
  end

  private

  def field(name, label, value, type:, width: nil, **options)
    div do
      label(for: "search_#{name}", class: "block text-xs text-muted mb-1") { label }
      input(type: type, name: name, id: "search_#{name}", value: value, class: "block #{INPUT} #{width}", **options)
    end
  end

  def cleared_path = @keep.any? ? "#{@action}?#{@keep.to_query}" : @action
end
