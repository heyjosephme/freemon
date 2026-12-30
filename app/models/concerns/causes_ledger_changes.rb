# frozen_string_literal: true

# For the records whose saving or deletion posts journal entries (an expense,
# a sale, a year): whatever the history records while one is being saved or
# destroyed is put down to it (LedgerHistory.caused_by).
#
# It wraps the methods themselves, not callbacks: an around_save is not around
# the after_save callbacks, which is where entries are posted.
module CausesLedgerChanges
  def save(**) = LedgerHistory.caused_by(self, new_record? ? "created" : "updated") { super }

  def save!(**) = LedgerHistory.caused_by(self, new_record? ? "created" : "updated") { super }

  def destroy = LedgerHistory.caused_by(self, "destroyed") { super }
end
