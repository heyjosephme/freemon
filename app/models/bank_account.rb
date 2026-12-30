# frozen_string_literal: true

# 振込先: one of the bank accounts a book's taxpayer is paid into. A 請求書
# prints the one chosen on its form, which starts on the book's default
# (DefaultInBook). The label is only for choosing; it isn't printed.
#
# Each one is a journal account too: 「普通預金（サンプル銀行）」, an asset
# account of the book under 普通預金 (code 102-1, 102-2 …), made with the bank
# account and renamed with it. Expenses paid from it and sales received into
# it post there (JournalEntrySync). Deleting the bank account leaves the
# journal account and everything posted to it: history doesn't change, the
# account just isn't offered any more.
class BankAccount < ApplicationRecord
  include CausesLedgerChanges # its own journal account is made and renamed with it
  include DefaultInBook

  # 口座種別 as it is printed on a document, which is always Japanese; and each
  # one's term in the glossary, for the pages that show or choose it.
  PRINTED_ACCOUNT_TYPES = { "ordinary" => "普通", "checking" => "当座" }.freeze
  ACCOUNT_TYPE_TERMS = { "ordinary" => :ordinary_bank_account, "checking" => :checking_bank_account }.freeze

  # 預金 as the journal names each kind of account. Bookkeeping data: Japanese.
  JOURNAL_NAMES = { "ordinary" => "普通預金", "checking" => "当座預金" }.freeze

  belongs_to :book
  # Its account in the journal. Optional only so that the two can be saved in one go.
  belongs_to :account, optional: true

  before_save :keep_journal_account
  before_destroy :leave_the_templates

  enum :account_type, { ordinary: 0, checking: 1 }, default: :ordinary

  normalizes :label, :bank_name, :branch, :number, :holder, with: ->(value) { value.strip.presence }

  validates :bank_name, :number, presence: true

  def self.account_type_label(type) = Freemon::Glossary.term(ACCOUNT_TYPE_TERMS.fetch(type.to_s))

  def self.account_type_choices = ACCOUNT_TYPE_TERMS.keys.map { |type| [ account_type_label(type), type ] }

  def printed_account_type = PRINTED_ACCOUNT_TYPES[account_type]

  def account_type_label = self.class.account_type_label(account_type)

  # Enough to pay into. A row moved from an older profile may lack one of the
  # two, and then nothing is printed, as before.
  def complete? = bank_name.present? && number.present?

  # 銀行・支店・種別・番号 on one line, in the reader's language.
  def summary = [ bank_name, branch, account_type_label, number ].compact_blank.join(" ")

  # What a list or a select calls it.
  def display_name = label.presence || summary

  # 「普通預金（事業用）」: the label it is chosen by, else the bank's name.
  def journal_account_name = "#{JOURNAL_NAMES.fetch(account_type)}（#{label.presence || bank_name}）"

  private

  # Made with the bank account, and renamed with it.
  def keep_journal_account
    if account
      account.update!(name: journal_account_name) if account.name != journal_account_name
    else
      self.account = book.accounts.create!(code: next_journal_code, name: journal_account_name, account_type: :asset)
    end
  end

  # 102-1, 102-2 …: the first the book hasn't used.
  def next_journal_code
    taken = book.accounts.where("code LIKE ?", "#{JournalEntrySync::BANK}-%").pluck(:code)
    (1..).lazy.map { |number| "#{JournalEntrySync::BANK}-#{number}" }.find { |code| taken.exclude?(code) }
  end

  # A 定期経費 paid from here goes back to the book's default for its next bill.
  def leave_the_templates
    book.recurring_expenses.where(payment_account_id: account_id).update_all(payment_account_id: nil) if account_id
  end
end
