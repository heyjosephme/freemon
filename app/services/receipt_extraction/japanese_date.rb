# frozen_string_literal: true

module ReceiptExtraction
  # Re-reads a date as printed on a receipt, so the model's own parse can be
  # checked by code: 2026年12月3日, 2026/12/03, 令和8年12月3日, R8.12.3, 20261203.
  #
  # A two-digit year is ambiguous on a receipt ("08/12/03" is 2008 or 令和8年),
  # so `candidates` returns every reading and the caller accepts any of them.
  module JapaneseDate
    ERAS = { "令和" => 2018, "R" => 2018, "平成" => 1988, "H" => 1988, "昭和" => 1925, "S" => 1925 }.freeze
    SEP = /\s*[年月.\/\-]\s*/
    ERA = /(令和|平成|昭和|R|H|S)\s*(元|\d{1,2})#{SEP}(\d{1,2})#{SEP}(\d{1,2})/i
    WESTERN = /(?<!\d)(\d{4})#{SEP}(\d{1,2})#{SEP}(\d{1,2})(?!\d)/
    COMPACT = /(?<!\d)(20\d{2})(\d{2})(\d{2})(?!\d)/
    SHORT = /(?<!\d)(\d{2})#{SEP}(\d{1,2})#{SEP}(\d{1,2})(?!\d)/

    module_function

    def candidates(text)
      text = text.to_s.unicode_normalize(:nfkc)
      years, month, day =
        if (m = text.match(WESTERN) || text.match(COMPACT))
          [ [ m[1].to_i ], m[2], m[3] ]
        elsif (m = text.match(ERA))
          [ [ ERAS.fetch(m[1].upcase) + (m[2] == "元" ? 1 : m[2].to_i) ], m[3], m[4] ]
        elsif (m = text.match(SHORT))
          [ [ 2000 + m[1].to_i, ERAS["令和"] + m[1].to_i ], m[2], m[3] ]
        else
          return []
        end

      years.filter_map { |year| Date.new(year, month.to_i, day.to_i) if Date.valid_date?(year, month.to_i, day.to_i) }
    end
  end
end
