# frozen_string_literal: true

# One of the addresses a book's taxpayer issues documents from (自宅, 事務所).
# A 請求書 or 領収書 prints the one chosen on its form, which starts on the
# book's default (DefaultInBook). The label is only for choosing; it isn't
# printed.
class BusinessAddress < ApplicationRecord
  include DefaultInBook

  belongs_to :book

  normalizes :label, :postal_code, :address, with: ->(value) { value.strip.presence }

  validate :somewhere

  # What a list or a select calls it.
  def display_name = label.presence || [ postal_code, address ].compact_blank.join(" ")

  private

  # A row moved from an older profile may have a postal code alone.
  def somewhere
    errors.add(:address, :blank) if postal_code.blank? && address.blank?
  end
end
