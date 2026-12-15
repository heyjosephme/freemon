# frozen_string_literal: true

# The person who signs in: an email address and a password, and nothing about
# the business. What they keep books for is a Book.
class User < ApplicationRecord
  PASSWORD_LENGTH = 12..72 # bcrypt reads no further than 72 bytes
  DISPLAY_NAME_LENGTH = 40

  # The validations are written out below; their messages are in config/locales (auth.yml).
  has_secure_password validations: false
  has_many :sessions, dependent: :destroy
  # The books this user keeps. Read through here wherever "which books may
  # this person open?" is asked, so sharing a book can be added in one place.
  has_many :books, dependent: :restrict_with_exception

  normalizes :email_address, :unconfirmed_email_address, with: ->(email) { email.strip.downcase }
  # What the sidebar calls them, if they said. Never printed on a document.
  normalizes :display_name, with: ->(name) { name.strip.presence }

  validates :email_address, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }, uniqueness: true
  validates :password, presence: true, if: -> { password_digest.blank? }
  validates :password, length: { minimum: PASSWORD_LENGTH.min }, confirmation: true, allow_blank: true
  validate :password_fits_bcrypt
  # The account page asks for the current password before it changes the
  # password or the address: `password_challenge` (has_secure_password's
  # accessor) is checked whenever it is given, an empty one included.
  validate :password_challenge_is_the_password, unless: -> { password_challenge.nil? }
  validates :display_name, length: { maximum: DISPLAY_NAME_LENGTH }
  # A new address that is waiting to be confirmed (below). Whether it is
  # somebody else's is never said here: that only shows when it is confirmed.
  validates :unconfirmed_email_address, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_nil: true
  validate :unconfirmed_email_address_is_new, if: :unconfirmed_email_address
  # The language of the interface and of mail to this person (Freemon::Locale).
  validates :locale, inclusion: { in: ->(_user) { Freemon::Locale.available } }

  # The link that confirms an address (only asked for where mail is on:
  # Freemon::Mail). It stops working if the address changes. It still finds a
  # user who is verified already, so that they can be told so; it verifies and
  # signs in only once (EmailVerificationsController).
  EMAIL_VERIFICATION_EXPIRES_IN = 24.hours
  generates_token_for(:email_verification, expires_in: EMAIL_VERIFICATION_EXPIRES_IN) { email_address }

  # The link that confirms a change of address (the account page, where mail
  # is on). It is for one pending address of one current address, so it is
  # dead once that change is confirmed, replaced or cancelled.
  generates_token_for(:email_change, expires_in: EMAIL_VERIFICATION_EXPIRES_IN) { [ email_address, unconfirmed_email_address ] }

  def verified? = verified_at.present?

  # The pending address becomes the address. False, with nothing pending any
  # more, when there is none or it now belongs to someone else. `verified:`
  # says whether a link sent to the address brought us here; a change made
  # without mail leaves an address nobody has checked.
  def confirm_email_change(verified: true)
    address = unconfirmed_email_address_in_database
    return false if address.blank?

    self.password_challenge = nil # asked for when the change was requested
    update(email_address: address, unconfirmed_email_address: nil, verified_at: (Time.current if verified)) || abandon_email_change
  rescue ActiveRecord::RecordNotUnique
    abandon_email_change
  end

  # Always false: the answer of a confirmation that didn't happen.
  def abandon_email_change
    restore_attributes
    update_columns(unconfirmed_email_address: nil, updated_at: Time.current) if unconfirmed_email_address_in_database
    false
  end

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

  def password_challenge_is_the_password
    digest = password_digest_was
    return if digest.present? && BCrypt::Password.new(digest).is_password?(password_challenge)

    errors.add(:password_challenge, :invalid)
  end

  def unconfirmed_email_address_is_new
    errors.add(:unconfirmed_email_address, :unchanged) if unconfirmed_email_address == email_address
  end

  def password_fits_bcrypt
    errors.add(:password, :too_many_bytes, count: PASSWORD_LENGTH.max) if password.present? && password.bytesize > PASSWORD_LENGTH.max
  end
end
