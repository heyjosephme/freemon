# frozen_string_literal: true

# 事業者情報: the taxpayer a book is kept for, as its settings page has them:
# 屋号 and 氏名, how to reach them, and their インボイス registration. A book
# has one; Book#profile is that record, or a new one until it has been saved.
# Their addresses and bank accounts are the book's own lists (BusinessAddress,
# BankAccount). 請求書 and 領収書 print all of it; filing will read it too.
#
# `registered_on` is the 登録日 of the 登録番号. Nothing calculates with it yet.
class BusinessProfile < ApplicationRecord
  belongs_to :book

  REGISTRATION_NUMBER = /\AT\d{13}\z/

  normalizes :registration_number, with: ->(value) { value.unicode_normalize(:nfkc).delete(" -").upcase.presence }

  validates :registration_number, format: { with: REGISTRATION_NUMBER }, allow_nil: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :book_id, uniqueness: true
  validate :named

  # 屋号 over 氏名, each on its own line when both are set.
  def names = [ trade_name, name ].compact_blank

  private

  def named
    errors.add(:base, :unnamed) if names.empty?
  end
end
