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

  validates :name, presence: true

  # A book always has its chart of accounts: journal entries post to it by code.
  after_create { ChartOfAccounts.seed(self) }

  # 個人事業主 / 法人: the glossary's terms.
  ENTITY_TYPE_TERMS = { "sole_proprietor" => :sole_proprietor, "corporation" => :corporation }.freeze

  def entity_type_label = Freemon::Glossary.term(ENTITY_TYPE_TERMS.fetch(entity_type))

  # 事業者情報: the saved one, or a new one for this book until it has been saved.
  def profile = business_profile || BusinessProfile.new(book: self)
end
