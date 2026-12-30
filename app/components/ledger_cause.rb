# frozen_string_literal: true

# Why a version was recorded, in plain words: the record whose saving or
# deletion set it off (経費の変更, 年度の削除 …), linked when `records` still
# has it ({ ["Expense", 12] => the expense }, this book's). Which words is
# LedgerCauseWording's to say; a baseline has no reason and shows nothing.
class Components::LedgerCause < Components::Base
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

  # The words are chosen by LedgerCauseWording, which the year's export asks too.
  def wording = t(".#{LedgerCauseWording.key(@version)}")

  def path_to(record)
    case record
    when Expense then edit_fiscal_year_expense_path(record.fiscal_year_id, record)
    when Revenue then edit_fiscal_year_revenue_path(record.fiscal_year_id, record)
    when FiscalYear then edit_fiscal_year_path(record)
    when BankAccount then business_profile_path
    end
  end
end
