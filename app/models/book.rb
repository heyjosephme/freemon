# frozen_string_literal: true

# 帳簿: the complete records of one taxpayer. Its fiscal years (with their
# revenues, expenses and journal), chart of accounts, 定期経費, clients,
# documents, business profile (with its addresses and bank accounts) and
# receipt scans all belong to it, and it
# belongs to the user who keeps it. Most people have one; someone who also
# runs a company would keep a second.
#
# Code outside a request (callbacks, services, jobs, rake tasks) reaches a
# book through the record it is working on (`expense.book`), never through
# Current.
class Book < ApplicationRecord
  # What a first book is called until its owner renames it, in the language
  # of whoever it is being made for.
  def self.default_name = I18n.t("models.book.default_name")

  # Who it is kept for. A property of the book, not of the user: one person can
  # have their own taxes and a company's. Only 個人事業主 is implemented; the
  # column is here so that 法人 can be added without reshaping anything.
  enum :entity_type, { sole_proprietor: 0, corporation: 1 }, default: :sole_proprietor


  belongs_to :user
  has_many :fiscal_years, dependent: :restrict_with_exception
  has_many :accounts, dependent: :restrict_with_exception
  has_many :recurring_expenses, dependent: :restrict_with_exception
  has_many :clients, dependent: :restrict_with_exception
  has_many :documents, dependent: :restrict_with_exception
  has_many :receipt_scans, dependent: :restrict_with_exception
  has_one :business_profile, dependent: :restrict_with_exception
  has_many :business_addresses, dependent: :restrict_with_exception
  has_many :bank_accounts, dependent: :restrict_with_exception

  has_many :revenues, through: :fiscal_years
  has_many :expenses, through: :fiscal_years
  has_many :journal_entries, through: :fiscal_years
  # The history of its entries (LedgerHistory). Only ever added to, and never deleted with anything.
  has_many :ledger_versions, dependent: :restrict_with_exception
  # 開始仕訳: the entry that holds the opening balances (OpeningBalances), in
  # the book's earliest year.
  has_one :opening_entry, as: :source, class_name: "JournalEntry", dependent: :destroy

  validates :name, presence: true

  # A book always has its chart of accounts: journal entries post to it by code.
  after_create { ChartOfAccounts.seed(self) }

  # 個人事業主 / 法人: the glossary's terms.
  ENTITY_TYPE_TERMS = { "sole_proprietor" => :sole_proprietor, "corporation" => :corporation }.freeze

  def entity_type_label = Freemon::Glossary.term(ENTITY_TYPE_TERMS.fetch(entity_type))

  # --- where money is: the journal accounts a payment or a receipt can name

  # A bank account's own journal account, for each the book has now, the default first.
  def bank_journal_accounts = bank_accounts.default_first.includes(:account).filter_map(&:account)

  def cash_account = accounts.find_by(code: JournalEntrySync::CASH)

  def owner_account = accounts.find_by(code: JournalEntrySync::OWNER_INVESTMENT)

  # Where a new expense starts as paid from: the default bank account, else
  # 現金 where the book manages cash, else nil (the plain 普通預金).
  def default_payment_account = bank_accounts.default&.account || (cash_account if cash_managed?)

  # Where a sale starts as received: the default bank account. Without one it
  # is nil, which posts to the plain 普通預金.
  def default_deposit_account = bank_accounts.default&.account

  # 支払元 for a select, [[label, account id], …]: the bank accounts, 現金
  # (only while the book manages cash, `cash_managed`) and 事業主借. The labels
  # say what each is for someone who doesn't keep books ("事業用口座（…）",
  # "事業用の現金（レジ・金庫）", "個人のお金・カード"); the journal and the
  # reports keep the accounts' names. `current` is what the record has now,
  # kept in the list for that record even when it is no longer offered (a
  # deleted bank account's, or 現金 in a book that doesn't manage cash). The
  # blank choice is the plain 普通預金: offered to a book without bank accounts
  # (plain: :auto), always (true, for a record that never said) or never (false).
  def payment_source_choices(current: nil, plain: :auto)
    money_choices(current:, plain:, also: [ owner_account ].compact.map { |account| [ I18n.t("models.book.owner_money"), account.id ] })
  end

  # 入金先: the same without 事業主借.
  def deposit_choices(current: nil, plain: :auto) = money_choices(current:, plain:)

  # 支払先 this book's expenses have named, the latest used first: what the
  # 支払先 field suggests.
  def recent_payees(limit: 50)
    expenses.where.not(payee: nil).group(:payee)
            .order(Arel.sql("MAX(expenses.date) DESC, MAX(expenses.id) DESC")).limit(limit).pluck(:payee)
  end

  # 事業者情報: the saved one, or a new one for this book until it has been saved.
  def profile = business_profile || BusinessProfile.new(book: self)

  private

  def money_choices(current:, plain:, also: [])
    banks = bank_accounts.default_first.includes(:account).select(&:account)
    cash = cash_account
    choices = banks.map { |bank| [ I18n.t("models.book.bank_choice", name: bank.label.presence || bank.bank_name), bank.account_id ] }
    choices << [ I18n.t("models.book.plain_deposits", account: Freemon::Glossary.term(:ordinary_deposits)), nil ] if plain == true || (plain == :auto && banks.empty?)
    choices << [ I18n.t("models.book.cash_choice"), cash.id ] if cash && (cash_managed? || current == cash)
    choices += also
    choices << [ current.label, current.id ] if current && choices.map(&:last).exclude?(current.id)
    choices
  end
end
