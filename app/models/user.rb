# frozen_string_literal: true

# The person who signs in: an email address and a password, and nothing about
# the business. What they keep books for is a Book.
class User < ApplicationRecord
  PASSWORD_LENGTH = 12..72 # bcrypt reads no further than 72 bytes

  # The validations are written out below; their messages are in config/locales (auth.yml).
  has_secure_password validations: false
  has_many :sessions, dependent: :destroy
  # The books this user keeps. Read through here wherever "which books may
  # this person open?" is asked, so sharing a book can be added in one place.
  has_many :books, dependent: :restrict_with_exception

  normalizes :email_address, with: ->(email) { email.strip.downcase }

  validates :email_address, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }, uniqueness: true
  validates :password, presence: true, if: -> { password_digest.blank? }
  validates :password, length: { minimum: PASSWORD_LENGTH.min }, confirmation: true, allow_blank: true
  validate :password_fits_bcrypt
  # The language of the interface and of mail to this person (Freemon::Locale).
  validates :locale, inclusion: { in: ->(_user) { Freemon::Locale.available } }

  # The link that confirms an address (only asked for where mail is on:
  # Freemon::Mail). It stops working if the address changes. It still finds a
  # user who is verified already, so that they can be told so; it verifies and
  # signs in only once (EmailVerificationsController).
  EMAIL_VERIFICATION_EXPIRES_IN = 24.hours
  generates_token_for(:email_verification, expires_in: EMAIL_VERIFICATION_EXPIRES_IN) { email_address }

  def verified? = verified_at.present?

  # The address is theirs. Where mail is on, sign-up makes the user alone, and
  # this is where they get their first book.
  def verify!
    transaction do
      update!(verified_at: Time.current) unless verified?
      first_book!
    end
  end

  # The user's first book, made now if they have none: a sole proprietor's,
  # named in their language, with its chart of accounts and this year in it.
  def first_book!
    existing = books.order(:id).first
    return existing if existing

    transaction do
      book = I18n.with_locale(locale) { books.create!(name: Book.default_name) }
      book.fiscal_years.create!(year: FiscalYear.current_year)
      book
    end
  end

  # A new user with their first book: a sole proprietor's, with its chart of
  # accounts. Returns the user, saved, or unsaved with errors and no book.
  def self.register(attributes, book_name: Book.default_name)
    new(attributes).tap do |user|
      transaction { user.books.create!(name: book_name) if user.save }
    end
  end

  private

  def password_fits_bcrypt
    errors.add(:password, :too_many_bytes, count: PASSWORD_LENGTH.max) if password.present? && password.bytesize > PASSWORD_LENGTH.max
  end
end
