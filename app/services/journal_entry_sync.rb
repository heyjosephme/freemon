# frozen_string_literal: true

# Posts the journal entries for a revenue or an expense: it works out what
# should be posted and compares that with what is. An entry that is already
# right is left alone (same row, same timestamps), one that differs is
# corrected in place, one that is no longer wanted is deleted. Each entry of a
# record has a role (`sale`, `collection`, `payment`, `depreciation:2027`,
# `consumption_tax_accrual`, `consumption_tax_payment`, the book's `opening`),
# which is how the two are matched.
#
# Where money moves, it moves in the account the record names: an expense's
# 支払元 (a bank account's own journal account, 現金 or 事業主借), a sale's
# 入金先. A record that names none posts to the plain 普通預金 (102), as
# everything did before bank accounts were journal accounts. A sale stays in
# 売掛金 until it has a received_on; its collection is a second entry on that
# date, in that date's year (which, like the 消費税 payment, waits until the
# year exists).
#
# Assets spread over several years get one entry when bought and one 減価償却
# entry at the end of each year, in every fiscal year that exists so far
# (FiscalYear adds its own when it's created later).
#
# A FiscalYear is the source of its own 消費税 entries (税込経理方式): 租税公課 accrued
# at year-end as 未払金 and settled by the 3/31 deadline, or expensed on that date,
# depending on the year's consumption_tax_timing. The following year's entry waits
# until that year exists.
#
# Everything is looked up in the book of the record being posted: its years
# and its own copy of the accounts. This runs from model callbacks, so it
# never reads Current.
class JournalEntrySync
  # Maps Expense categories to Account codes
  CATEGORY_ACCOUNT_MAP = {
    "equipment" => "504",       # 消耗品費
    "office" => "505",          # 地代家賃
    "communication" => "503",   # 通信費
    "software" => "504",        # 消耗品費
    "transportation" => "502",  # 旅費交通費
    "books" => "507",           # 新聞図書費
    "other" => "510",           # 雑費
    "utilities" => "506",       # 水道光熱費
    "entertainment" => "512"    # 接待交際費
  }.freeze

  CASH = "101"            # 現金
  BANK = "102"            # 普通預金, for what names no bank account
  RECEIVABLE = "103"      # 売掛金
  EQUIPMENT = "150"       # 工具器具備品
  LUMP_SUM = "151"        # 一括償却資産
  SOFTWARE = "152"        # ソフトウェア
  OWNER_DRAWINGS = "190"  # 事業主貸
  PAYABLE = "202"         # 未払金
  OWNER_INVESTMENT = "290" # 事業主借
  CAPITAL = "300"         # 元入金
  SALES = "401"           # 売上高
  TAXES = "501"           # 租税公課
  DEPRECIATION = "511"    # 減価償却費

  # An entry as it should be: its lines are [account, "debit" / "credit", yen], in the order they are written.
  Posting = Data.define(:role, :fiscal_year, :date, :description, :lines) do
    def same_as?(entry) = same_heading?(entry) && same_lines?(entry)

    def same_heading?(entry)
      entry.fiscal_year_id == fiscal_year.id && entry.date == date && entry.description == description
    end

    def same_lines?(entry)
      entry.lines.sort_by(&:id).map { |line| [ line.account_id, line.side, line.amount ] } == lines.map { |account, side, amount| [ account.id, side, amount ] }
    end
  end

  def self.sync(source)
    new(source).sync
  end

  def self.destroy(source)
    entries_of(source).destroy_all
  end

  def self.entries_of(source) = JournalEntry.where(source: source)

  # Makes the source's entries the ones wanted, touching only what differs.
  #
  # An entry from before roles that the migration could give none is adopted
  # when it is exactly an entry wanted, and otherwise goes with the rest that
  # nothing wants.
  def self.reconcile(source, wanted)
    JournalEntry.transaction do
      existing = entries_of(source).includes(:lines).order(:id).to_a
      kept = wanted.map do |posting|
        entry = existing.find { |candidate| candidate.role == posting.role } ||
                existing.find { |candidate| candidate.role.nil? && posting.same_as?(candidate) } ||
                JournalEntry.new(source: source)
        existing.delete(entry)
        write(entry, posting)
      end
      existing.each(&:destroy!)
      kept
    end
  end

  # Lines that differ are replaced together, so they stay in the order of a first posting.
  def self.write(entry, posting)
    return entry.tap { entry.update_columns(role: posting.role) } if entry.persisted? && entry.role.nil? && posting.same_as?(entry) # adopted as it is

    entry.assign_attributes(role: posting.role, fiscal_year: posting.fiscal_year, date: posting.date, description: posting.description)
    replace_lines = entry.new_record? || !posting.same_lines?(entry)
    if replace_lines
      entry.lines.destroy_all
      posting.lines.each { |account, side, amount| entry.lines.build(account: account, side: side, amount: amount) }
      entry.updated_at = Time.current if entry.persisted?
    end
    # Whether the lines are saved never depends on the clock: updated_at may not have moved.
    entry.save! if replace_lines || entry.changed?
    entry
  end
  private_class_method :write

  def initialize(source)
    @source = source
    @book = source.book
    @wanted = []
  end

  def sync
    case @source
    when Revenue then sync_revenue
    when Expense then sync_expense
    when FiscalYear then sync_consumption_tax
    end
    self.class.reconcile(@source, @wanted)
  end

  private

  # The whole sale is 売上高. 源泉徴収税額 is the owner's income tax, paid by the
  # client on their behalf, so that part is 事業主貸 and never a receivable.
  def sync_revenue
    post("sale", @source.fiscal_year, @source.date, "売上: #{@source.client_name}",
         debit: { RECEIVABLE => @source.received_amount, OWNER_DRAWINGS => @source.withholding_tax },
         credit: { SALES => @source.amount })
    collect_revenue
  end

  # 入金: what the client paid leaves 売掛金 for the account it came into.
  def collect_revenue
    received_on = @source.received_on or return
    fiscal_year = @book.fiscal_years.find_by(year: received_on.year) or return

    post("collection", fiscal_year, received_on, "入金: #{@source.client_name}",
         debit: { (@source.deposit_account || BANK) => @source.received_amount }, credit: { RECEIVABLE => @source.received_amount })
  end

  def sync_expense
    if @source.depreciable?
      sync_depreciable_asset
    elsif @source.small_asset_special?
      paid_in_full(DEPRECIATION, "少額減価償却資産")
    else
      paid_in_full(CATEGORY_ACCOUNT_MAP[@source.category], "経費")
    end
  end

  # 支払元: the bank account's own account, 現金 or 事業主借; 普通預金 when the expense names none.
  def paid_from = @source.payment_account || BANK

  # Expensed when paid: the business share to the expense account, the private share to 事業主貸.
  def paid_in_full(account, label)
    deductible = @source.deductible_amount
    post("payment", @source.fiscal_year, @source.date, "#{label}: #{@source.description}",
         debit: { account => deductible, OWNER_DRAWINGS => @source.amount - deductible }, credit: { paid_from => @source.amount })
  end

  def sync_depreciable_asset
    account = asset_account
    post("payment", @source.fiscal_year, @source.date, "資産の取得: #{@source.description}",
         debit: { account => @source.amount }, credit: { paid_from => @source.amount })

    @source.write_off_schedule.each do |year, charge|
      fiscal_year = @book.fiscal_years.find_by(year: year) or next
      business = charge * @source.business_ratio / 100
      post("depreciation:#{year}", fiscal_year, Date.new(year, 12, 31), "減価償却: #{@source.description}",
           debit: { DEPRECIATION => business, OWNER_DRAWINGS => charge - business }, credit: { account => charge })
    end
  end

  def sync_consumption_tax
    tax = @source.consumption_tax_payable
    return unless tax.positive?

    label = "#{@source.year}年分 消費税"
    following = @source.following_year
    paid_on = Date.new(@source.year + 1, 3, 31)
    bank = tax_payment_account(paid_on)

    if @source.consumption_tax_accrued?
      post("consumption_tax_accrual", @source, Date.new(@source.year, 12, 31), "#{label}（未払計上）", debit: { TAXES => tax }, credit: { PAYABLE => tax })
      post("consumption_tax_payment", following, paid_on, "#{label}の納付", debit: { PAYABLE => tax }, credit: { bank => tax }) if following
    elsif following
      post("consumption_tax_payment", following, paid_on, "#{label}の納付", debit: { TAXES => tax }, credit: { bank => tax })
    end
  end

  # 消費税 is paid from the book's default bank account. For a book that was
  # kept before bank accounts were journal accounts (bank_ledgers_since), a
  # payment made before that day stays on the plain 普通預金, where the
  # receipts of that time are.
  def tax_payment_account(paid_on)
    since = @book.bank_ledgers_since
    return BANK if since && paid_on < since

    @book.bank_accounts.default&.account || BANK
  end

  def asset_account
    return LUMP_SUM if @source.lump_sum_3_year?

    @source.software? ? SOFTWARE : EQUIPMENT
  end

  # Zero amounts (e.g. no private share) get no line, and an entry with no line isn't wanted.
  # An account is named by its code, or given as the record's own choice.
  def post(role, fiscal_year, date, description, debit:, credit:)
    lines = { "debit" => debit, "credit" => credit }.flat_map do |side, amounts|
      amounts.filter_map { |account, amount| [ find_account(account), side, amount ] if amount.positive? }
    end
    @wanted << Posting.new(role, fiscal_year, date, description, lines) if lines.any?
  end

  def find_account(account)
    account.is_a?(Account) ? account : @book.accounts.find_by!(code: account)
  end
end
