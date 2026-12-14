# frozen_string_literal: true

# 事業者情報: who issues a book's 請求書 and 領収書. A book has one, edited on
# its settings page; Book#profile is that record, or a new one until it has
# been saved.
class BusinessProfile < ApplicationRecord
  belongs_to :book

  BANK_ACCOUNT_TYPE_LABELS = { "ordinary" => "普通", "checking" => "当座" }.freeze
  REGISTRATION_NUMBER = /\AT\d{13}\z/

  enum :bank_account_type, { ordinary: 0, checking: 1 }, default: :ordinary

  normalizes :registration_number, with: ->(value) { value.unicode_normalize(:nfkc).delete(" -").upcase.presence }

  validates :registration_number, format: { with: REGISTRATION_NUMBER, message: "「T」と13桁の数字で入力してください" }, allow_nil: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP, message: "形式が正しくありません" }, allow_blank: true
  validates :book_id, uniqueness: true
  validate :named

  # 屋号 over 氏名, each on its own line when both are set.
  def names = [ trade_name, name ].compact_blank

  def bank_account_type_label = BANK_ACCOUNT_TYPE_LABELS[bank_account_type]

  def bank_details? = bank_name.present? && bank_account_number.present?

  private

  def named
    errors.add(:base, "屋号か氏名のどちらかを入力してください") if names.empty?
  end
end
