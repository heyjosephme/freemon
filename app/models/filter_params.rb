# frozen_string_literal: true

# How the lists' filters (ExpenseFilter, JournalFilter) read what a request
# sent: each value is taken as text, a whole number or a day, or as nothing
# when it isn't one, so a stale or made-up link is read as far as it makes
# sense and never raises.
module FilterParams
  # Text as it is compared: full-width and half-width forms alike, without case.
  def self.fold(string) = string.to_s.unicode_normalize(:nfkc).downcase

  private

  # A param as text, or nil: blank, or not a single value (q[]=…, q[a]=…).
  def text(params, key)
    value = params[key]
    return unless value.is_a?(String) || value.is_a?(Integer)

    value.to_s.unicode_normalize(:nfkc).strip.presence
  rescue ArgumentError, Encoding::CompatibilityError # bytes that aren't text
    nil
  end

  # A whole number of yen (or a month, or an entry's number), however it was typed: "１２,０００", "¥12000".
  def number(params, key)
    digits = text(params, key)&.delete(",¥ ")
    digits.to_i if digits&.match?(/\A\d{1,12}\z/)
  end

  # A day as a date field sends it (2099-02-03; slashes too), or nil when there is no such day.
  def date(params, key)
    year, month, day = text(params, key)&.match(%r{\A(\d{4})[-/](\d{1,2})[-/](\d{1,2})\z})&.captures&.map(&:to_i)
    Date.new(year, month, day) if year && Date.valid_date?(year, month, day)
  end
end
