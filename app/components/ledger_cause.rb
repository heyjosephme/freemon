# frozen_string_literal: true

# Why a version was recorded, in plain words: the record whose saving or
# deletion set it off (経費の変更, 年度の削除 …), linked when `records` still
# has it ({ ["Expense", 12] => the expense }, this book's). A version with no
# record behind it was typed in directly; a baseline has no reason; a cause
# nothing here knows gets a neutral word, never an error.
class Components::LedgerCause < Components::Base
  # By the record's kind as the locale files name it (expense, fiscal_year …): what can have happened to it.
  KNOWN = {
    expense: %w[created updated destroyed], revenue: %w[created updated destroyed],
    fiscal_year: %w[created updated destroyed], bank_account: %w[created updated destroyed], book: %w[created updated]
  }.freeze

  def initialize(version:, records: {})
    @version = version
    @records = records
  end

  def view_template
    return if @version.baseline?

    path = path_to(@records[[ @version.trigger_type, @version.trigger_id ]])
    path ? a(href: path, class: LINK) { wording } : plain(wording)
  end

  private

  def wording
    type, event = @version.trigger_type, @version.trigger_event
    if type.nil? then t(".direct")
    elsif KNOWN[type.underscore.to_sym]&.include?(event) then t(".#{type.underscore}.#{event}")
    else t(".other")
    end
  end

  def path_to(record)
    case record
    when Expense then edit_fiscal_year_expense_path(record.fiscal_year_id, record)
    when Revenue then edit_fiscal_year_revenue_path(record.fiscal_year_id, record)
    when FiscalYear then edit_fiscal_year_path(record)
    when BankAccount then business_profile_path
    end
  end
end
