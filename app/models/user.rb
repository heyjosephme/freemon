# frozen_string_literal: true

# The person who signs in: an email address and a password, and nothing about
# the business. What they keep books for is a Book.
class User < ApplicationRecord
  PASSWORD_LENGTH = 12..72 # bcrypt reads no further than 72 bytes

  # The validations are written out below, for Japanese messages.
  has_secure_password validations: false
  has_many :sessions, dependent: :destroy
  # The books this user keeps. Read through here wherever "which books may
  # this person open?" is asked, so sharing a book can be added in one place.
  has_many :books, dependent: :restrict_with_exception

  normalizes :email_address, with: ->(email) { email.strip.downcase }

  validates :email_address, presence: { message: "メールアドレスを入力してください" },
                            format: { with: URI::MailTo::EMAIL_REGEXP, message: "メールアドレスの形式が正しくありません", allow_blank: true },
                            uniqueness: { message: "このメールアドレスは使えません" }
  validates :password, presence: { message: "パスワードを入力してください" }, if: -> { password_digest.blank? }
  validates :password, length: { minimum: PASSWORD_LENGTH.min, message: "パスワードは#{PASSWORD_LENGTH.min}文字以上で入力してください" },
                       confirmation: { message: "確認用のパスワードが一致しません" }, allow_blank: true
  validate :password_fits_bcrypt
  # The language of the interface and of mail to this person (Freemon::Locale).
  validates :locale, inclusion: { in: ->(_user) { Freemon::Locale.available } }

  # A new user with their first book: a sole proprietor's, with its chart of
  # accounts. Returns the user, saved, or unsaved with errors and no book.
  def self.register(attributes, book_name: Book::DEFAULT_NAME)
    new(attributes).tap do |user|
      transaction { user.books.create!(name: book_name) if user.save }
    end
  end

  private

  def password_fits_bcrypt
    errors.add(:password, "パスワードが長すぎます（#{PASSWORD_LENGTH.max}バイトまで）") if password.present? && password.bytesize > PASSWORD_LENGTH.max
  end
end
