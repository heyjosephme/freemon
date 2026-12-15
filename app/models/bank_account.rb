# frozen_string_literal: true

# 振込先: one of the bank accounts a book's taxpayer is paid into. A 請求書
# prints the one chosen on its form, which starts on the book's default
# (DefaultInBook). The label is only for choosing; it isn't printed.
#
# Not built yet: each bank account is meant to get its own 普通預金
# sub-account in the journal later (what was paid from where, opening
# balances). Today the journal knows one 普通預金 (102) and nothing here posts.
class BankAccount < ApplicationRecord
  include DefaultInBook

  # 口座種別 as it is printed on a document, which is always Japanese; and each
  # one's term in the glossary, for the pages that show or choose it.
  PRINTED_ACCOUNT_TYPES = { "ordinary" => "普通", "checking" => "当座" }.freeze
  ACCOUNT_TYPE_TERMS = { "ordinary" => :ordinary_bank_account, "checking" => :checking_bank_account }.freeze

  belongs_to :book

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
end
