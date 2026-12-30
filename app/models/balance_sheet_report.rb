# frozen_string_literal: true

# What the 貸借対照表 says at the end of a year, and so what each account's
# page of the 総勘定元帳 must start and end with: both read it from here, so
# the ledger's closing balances can't differ from the sheet's.
#
# Asset, liability and equity accounts carry over from the book's earlier
# years (an asset bought last year is still on the books), except 事業主貸 and
# 事業主借, which are closed into 元入金 at every year end and start each year
# at nothing. 元入金 is what the business started the year with: the opening
# balances' 元入金 (the 開始仕訳 of the book's earliest year, OpeningBalances),
# plus what earlier years left: their income, plus 事業主借, less 事業主貸.
# Revenue and expense accounts start every year at nothing.
#
# Amounts are on each account's normal side: debit for assets and expenses,
# credit for the rest.
class BalanceSheetReport
  OWNER_DRAWINGS = JournalEntrySync::OWNER_DRAWINGS     # 事業主貸
  OWNER_INVESTMENT = JournalEntrySync::OWNER_INVESTMENT # 事業主借
  CAPITAL = JournalEntrySync::CAPITAL                   # 元入金
  CLOSED_YEARLY = [ OWNER_DRAWINGS, OWNER_INVESTMENT ].freeze

  attr_reader :fiscal_year

  def initialize(fiscal_year)
    @fiscal_year = fiscal_year
    @book = fiscal_year.book
  end

  # { account => balance at the year's end }, in the order of their codes.
  def asset_totals = accounts_of("asset").to_h { |account| [ account, closing_balance(account) ] }

  def liability_totals = accounts_of("liability").to_h { |account| [ account, closing_balance(account) ] }

  # 元入金's own account is part of the 元入金 line (`opening_capital`), not a line of its own.
  def equity_totals = accounts_of("equity").reject { |account| account.code == CAPITAL }.to_h { |account| [ account, closing_balance(account) ] }

  # 元入金（期首）.
  def opening_capital
    capital = accounts.find { |account| account.code == CAPITAL }
    (capital ? opening_balance(capital) + movement(capital) : capital_brought_forward)
  end

  def net_income = income(this_year)

  def total_assets = asset_totals.values.sum

  def total_liabilities = liability_totals.values.sum

  def total_liabilities_and_equity = total_liabilities + equity_totals.values.sum + opening_capital + net_income

  def balanced? = total_assets == total_liabilities_and_equity

  # 前期繰越: what the account's page of the 総勘定元帳 starts the year with.
  def opening_balance(account)
    if account.code == CAPITAL then balance(earlier, account) + capital_brought_forward
    elsif carries_over?(account) then balance(earlier, account)
    else 0
    end
  end

  # What the year's own entries add to the account.
  def movement(account) = balance(this_year, account)

  def closing_balance(account) = opening_balance(account) + movement(account)

  private

  def carries_over?(account) = (account.asset? || account.liability? || account.equity?) && CLOSED_YEARLY.exclude?(account.code)

  # What earlier years left to 元入金 besides its own account: their income, plus 事業主借, less 事業主貸.
  def capital_brought_forward
    income(earlier) + code_balance(earlier, OWNER_INVESTMENT) - code_balance(earlier, OWNER_DRAWINGS)
  end

  def accounts = @accounts ||= @book.accounts.ordered.to_a

  def accounts_of(type) = accounts.select { |account| account.account_type == type }

  # { [account id, "debit" / "credit"] => yen } over this year's entries, and over every earlier year's.
  def this_year = @this_year ||= sums(@book.fiscal_years.where(id: fiscal_year.id))

  def earlier = @earlier ||= sums(@book.fiscal_years.where(year: ...fiscal_year.year))

  def sums(fiscal_years)
    JournalEntryLine.joins(:journal_entry).where(journal_entries: { fiscal_year_id: fiscal_years.select(:id) }).group(:account_id, :side).sum(:amount)
  end

  def balance(sums, account)
    debits, credits = sums.fetch([ account.id, "debit" ], 0), sums.fetch([ account.id, "credit" ], 0)
    account.debit_normal? ? debits - credits : credits - debits
  end

  def code_balance(sums, code)
    account = accounts.find { |candidate| candidate.code == code }
    account ? balance(sums, account) : 0
  end

  # Revenue less expenses.
  def income(sums)
    accounts_of("revenue").sum { |account| balance(sums, account) } - accounts_of("expense").sum { |account| balance(sums, account) }
  end
end
