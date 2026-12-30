# frozen_string_literal: true

# A record's versions, latest first (ShowsLedgerHistory::History): for each,
# when it was recorded (Tokyo time), what happened, why, who, and what it
# says. A correction shows what changed, before and after; a first or a last
# version shows everything. Account codes and names are the version's own, as
# they were when it was recorded. Read-only: there is nothing to press here
# but the link to the rest of a long history.
class Components::LedgerVersions < Components::Base
  STAMP = "%Y-%m-%d %H:%M"
  ARROW = "→"

  def initialize(history:, all_path:)
    @history = history
    @all_path = all_path
  end

  def view_template
    render Card.new do
      ol(class: "divide-y divide-line") do
        @history.changes.each { |change| li(class: "py-4 first:pt-0 last:pb-0") { version(change) } }
      end
    end
    return unless @history.hidden.positive?

    p(class: "mt-4 text-sm") { a(href: @all_path, class: LINK) { t(".show_all", count: @history.hidden) } }
  end

  private

  def version(change)
    recorded = change.version
    div(class: "flex flex-wrap items-baseline gap-x-4 gap-y-1") do
      time(datetime: recorded.recorded_at.iso8601, class: "text-sm tabular-nums text-muted whitespace-nowrap") { recorded.recorded_at.in_time_zone.strftime(STAMP) }
      span(class: "text-sm font-medium text-ink") { t(".events.#{recorded.event}") }
      span(class: "text-sm text-ink") { render LedgerCause.new(version: recorded, records: @history.causes) }
      span(class: "ml-auto text-sm text-muted") { who(recorded) }
    end
    dl(class: "mt-2 space-y-1 text-sm") do
      change.fields.each { |field| field_row(change, field) }
      change.lines.each { |line| line_row(line) }
    end
  end

  # The person by the name they chose, never by their address; nobody when nobody was signed in.
  def who(recorded)
    return "" if recorded.user_id.nil?

    (@history.book.user.display_name.presence if recorded.user_id == @history.book.user_id) || t(".someone")
  end

  def field_row(change, field)
    row(t(".fields.#{field.name}")) do
      if change.correction?
        span(class: "text-muted") { shown(field.name, field.before) }
        plain " #{ARROW} "
      end
      span(class: "text-ink") { shown(field.name, field.after) }
    end
  end

  def line_row(line)
    row(line.side == "debit" ? term(:debit) : term(:credit)) do
      span(class: "text-ink") { account(line) }
      plain " "
      case line.kind
      when :changed
        span(class: "nums-financial text-muted") { yen(line.before) }
        plain " #{ARROW} "
        span(class: "nums-financial text-ink") { yen(line.after) }
      when :added
        span(class: "nums-financial text-ink") { yen(line.after) }
        plain " "
        render Badge.new(text: t(".line_added"))
      when :removed
        span(class: "nums-financial text-muted") { yen(line.before) }
        plain " "
        render Badge.new(text: t(".line_removed"))
      else
        span(class: "nums-financial text-ink") { yen(line.after) }
      end
    end
  end

  def row(label, &)
    div(class: "flex gap-3") do
      dt(class: "w-24 shrink-0 text-muted") { label }
      dd(class: "min-w-0", &)
    end
  end

  def shown(name, value)
    name == "account_type" ? Account.account_type_label(value) : value.to_s
  end

  # "510 雑費", as recorded; a standard account's name through the glossary, as Account#label shows it.
  def account(line)
    name = ChartOfAccounts.standard?(line.code, line.name) ? Freemon::Glossary.term_for(line.name) : line.name
    "#{line.code} #{name}"
  end
end
