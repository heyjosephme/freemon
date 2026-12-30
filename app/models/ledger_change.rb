# frozen_string_literal: true

# What one version of the history says next to the one before it: for a
# correction, what changed, before and after; for a first or a last version,
# everything it holds. Plain data for the history pages; it has no text of
# its own.
#
# An entry's lines are matched by account (its id) and side. A line whose
# amount moved is `changed`; one with no counterpart before is `added`, one
# with none after is `removed`; a line that didn't move is left out of a
# correction. The account's code and name are the version's own, as they were
# when it was recorded.
class LedgerChange
  ENTRY_FIELDS = %w[date year description].freeze
  ACCOUNT_FIELDS = %w[code name account_type].freeze

  Field = Data.define(:name, :before, :after)
  Line = Data.define(:kind, :side, :code, :name, :before, :after)

  attr_reader :version, :previous

  def initialize(version, previous = nil)
    @version = version
    @previous = previous
  end

  # A correction is shown as what changed; anything else as all it holds.
  def correction? = version.event == "corrected" && @previous.present?

  def fields
    names = version.record_type == LedgerHistory::ACCOUNT ? ACCOUNT_FIELDS : ENTRY_FIELDS
    names.filter_map do |name|
      before, after = @previous&.content&.[](name), version.content[name]
      if correction? then Field.new(name, before, after) unless before == after
      else Field.new(name, nil, after)
      end
    end
  end

  def lines
    now = version.content.fetch("lines", [])
    return now.map { |line| line_of(:whole, line, nil, line["amount"]) } unless correction?

    waiting = @previous.content.fetch("lines", []).group_by { |line| key(line) }
    kept = now.filter_map do |line|
      before = waiting[key(line)]&.shift
      if before.nil? then line_of(:added, line, nil, line["amount"])
      elsif before["amount"] != line["amount"] then line_of(:changed, line, before["amount"], line["amount"])
      end
    end
    kept + waiting.values.flatten.map { |line| line_of(:removed, line, line["amount"], nil) }
  end

  private

  def key(line) = line.values_at("account_id", "side")

  def line_of(kind, line, before, after) = Line.new(kind, line["side"], line["account_code"], line["account_name"], before, after)
end
