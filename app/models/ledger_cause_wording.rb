# frozen_string_literal: true

# Which words say why a version of the history was recorded: the key, under
# `components.ledger_cause`, of the record whose saving or deletion set it off
# ("expense.updated": 経費の変更). The history pages and the year's export ask
# here, so that both say the same thing. A version with no record behind it
# was typed in directly; a baseline has no reason; a cause nothing here knows
# gets a neutral word, never an error.
module LedgerCauseWording
  # By the record's kind as the locale files name it: what can have happened to it.
  KNOWN = {
    expense: %w[created updated destroyed], revenue: %w[created updated destroyed],
    fiscal_year: %w[created updated destroyed], bank_account: %w[created updated destroyed], book: %w[created updated]
  }.freeze

  def self.key(version)
    type, event = version.trigger_type, version.trigger_event
    if version.baseline? then nil
    elsif type.nil? then "direct"
    elsif KNOWN[type.underscore.to_sym]&.include?(event) then "#{type.underscore}.#{event}"
    else "other"
    end
  end
end
