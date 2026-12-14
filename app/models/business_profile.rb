# frozen_string_literal: true

# 事業者情報: who issues a book's 請求書 and 領収書. A book has one, edited on
# its settings page; Book#profile is that record, or a new one until it has
# been saved.
class BusinessProfile < ApplicationRecord
  belongs_to :book

  # 口座種別 as it is printed on a document, which is always Japanese; and each
  # one's term in the glossary, for the pages that show or choose it.
  PRINTED_BANK_ACCOUNT_TYPES = { "ordinary" => "普通", "checking" => "当座" }.freeze
  BANK_ACCOUNT_TYPE_TERMS = { "ordinary" => :ordinary_bank_account, "checking" => :checking_bank_account }.freeze
  REGISTRATION_NUMBER = /\AT\d{13}\z/

  enum :bank_account_type, { ordinary: 0, checking: 1 }, default: :ordinary

  normalizes :registration_number, with: ->(value) { value.unicode_normalize(:nfkc).delete(" -").upcase.presence }

  validates :registration_number, format: { with: REGISTRATION_NUMBER }, allow_nil: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :book_id, uniqueness: true
  validate :named

  # 屋号 over 氏名, each on its own line when both are set.
  def names = [ trade_name, name ].compact_blank

  def printed_bank_account_type = PRINTED_BANK_ACCOUNT_TYPES[bank_account_type]

  def self.bank_account_type_label(type) = Freemon::Glossary.term(BANK_ACCOUNT_TYPE_TERMS.fetch(type.to_s))

  def self.bank_account_type_choices = BANK_ACCOUNT_TYPE_TERMS.keys.map { |type| [ bank_account_type_label(type), type ] }

  def bank_account_type_label = self.class.bank_account_type_label(bank_account_type)

  def bank_details? = bank_name.present? && bank_account_number.present?

  private

  def named
    errors.add(:base, :unnamed) if names.empty?
  end
end
