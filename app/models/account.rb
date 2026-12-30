# frozen_string_literal: true

class Account < ApplicationRecord
  enum :account_type, {
    asset: 0,      # 資産
    liability: 1,  # 負債
    equity: 2,     # 資本
    revenue: 3,    # 収益
    expense: 4     # 費用
  }

  # Each type's term in the glossary, in the order they are listed.
  ACCOUNT_TYPE_TERMS = {
    "asset" => :assets, "liability" => :liabilities, "equity" => :equity, "revenue" => :revenue_accounts, "expense" => :expense_accounts
  }.freeze

  belongs_to :book
  has_many :journal_entry_lines, dependent: :restrict_with_error
  # The bank account it is the journal's side of, if any (and while that exists).
  has_one :bank_account, dependent: :restrict_with_error

  # Its code, name and type are in the history of the books (LedgerHistory), however it was made or changed.
  after_save { LedgerHistory.record_account(self) }
  after_destroy { LedgerHistory.record_account_deletion(self) }

  validates :code, presence: true, uniqueness: { scope: :book_id }
  validates :name, presence: true
  validates :account_type, presence: true

  scope :ordered, -> { order(:code) }
  scope :by_type, ->(type) { where(account_type: type).order(:code) }

  # The name as the interface shows it. The stored name is bookkeeping data
  # and is never translated. A standard account (still at its default code and
  # name) is an official term: "普通預金" in Japanese, "Ordinary deposits
  # (普通預金)" elsewhere, from the glossary. An account of the user's own is
  # its name, with the English name they gave it in front when reading English.
  def label
    if standard?
      Freemon::Glossary.term_for(name)
    else
      Freemon::Glossary.gloss((name_en.presence if I18n.locale == :en), name)
    end
  end

  def standard? = ChartOfAccounts.standard?(code, name)

  def display_name
    "#{code} #{label}"
  end

  # Normal balance side: assets/expenses are debit-normal, liabilities/equity/revenue are credit-normal
  def debit_normal?
    asset? || expense?
  end

  def self.account_type_label(type) = Freemon::Glossary.term(ACCOUNT_TYPE_TERMS.fetch(type.to_s))

  def account_type_label = self.class.account_type_label(account_type)
end
