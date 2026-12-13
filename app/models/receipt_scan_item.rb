# frozen_string_literal: true

# One receipt as the model read it (`extracted`, kept exactly as returned) with
# the deterministic checks on each field (`checks`: field => status and reason).
# `confirmed` and `expense` are for the review screen that comes next.
class ReceiptScanItem < ApplicationRecord
  belongs_to :receipt_scan, inverse_of: :items
  belongs_to :expense, optional: true

  # The fields a person has to look at.
  def flagged_fields
    checks.select { |_, check| check["status"] != "ok" }.keys
  end
end
