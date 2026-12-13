# frozen_string_literal: true

# "The same again, a month later": what 複製 does to a revenue's or a
# document's dates, and to the month written in a document's text.
module MonthShift
  DIGIT = "[0-9０-９]"
  # Only these explicit forms: 2026年11月 (with or without 分 / 度 after it),
  # and a bare 11月分 or 11月度. Any other 月 (3月末納品, 6か月, 令和8年11月分)
  # is left as written.
  PATTERN = /(?<!#{DIGIT})(?<year>#{DIGIT}{4})年(?<month>#{DIGIT}{1,2})月|(?<![0-9０-９年])(?<bare>#{DIGIT}{1,2})月(?=[分度])/
  FULL_WIDTH = "０-９"

  module_function

  # A month later; a month-end date stays at month-end (9/30 → 10/31).
  def date(date) = date == date.end_of_month ? date.next_month.end_of_month : date.next_month

  # The text with each month reference moved on a month. December rolls into
  # January, taking the year with it when the year is written.
  def text(text)
    return text if text.blank?

    text.gsub(PATTERN) do |match|
      found = Regexp.last_match
      month = number(found[:month] || found[:bare])
      next match unless month.between?(1, 12)

      following = month % 12 + 1
      if found[:year]
        year = number(found[:year]) + (month == 12 ? 1 : 0)
        "#{written(year, found[:year])}年#{written(following, found[:month])}月"
      else
        "#{written(following, found[:bare])}月"
      end
    end
  end

  def number(digits) = digits.tr(FULL_WIDTH, "0-9").to_i

  # In the style of the original: full-width digits stay full-width, 03 stays zero-padded.
  def written(number, original)
    digits = original.match?(/\A[0０]./) ? format("%02d", number) : number.to_s
    original.match?(/[#{FULL_WIDTH}]/) ? digits.tr("0-9", FULL_WIDTH) : digits
  end
end
