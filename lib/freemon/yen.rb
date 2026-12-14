# frozen_string_literal: true

module Freemon
  # Amounts are yen everywhere, written the same way in every language:
  # ¥1,234,567, and -¥1,234 for a negative one. Nothing here reads the locale.
  module Yen
    module_function

    def format(amount)
      digits = amount.abs.to_s.reverse.scan(/\d{1,3}/).join(",").reverse
      "#{"-" if amount.negative?}¥#{digits}"
    end
  end
end
