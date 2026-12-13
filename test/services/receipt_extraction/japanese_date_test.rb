# frozen_string_literal: true

require "test_helper"

class ReceiptExtraction::JapaneseDateTest < ActiveSupport::TestCase
  CASES = {
    "2026年12月3日" => %w[2026-12-03],
    "2026/12/03 14:05" => %w[2026-12-03],
    "2026-12-3" => %w[2026-12-03],
    "2026.12.03" => %w[2026-12-03],
    "20261203" => %w[2026-12-03],
    "２０２６年１２月３日(木)" => %w[2026-12-03],        # full-width digits
    "令和8年12月3日" => %w[2026-12-03],
    "令和 8年12月 3日" => %w[2026-12-03],
    "令和元年5月1日" => %w[2019-05-01],
    "平成31年4月30日" => %w[2019-04-30],
    "昭和64年1月7日" => %w[1989-01-07],
    "R8.12.3" => %w[2026-12-03],
    "r08/12/03" => %w[2026-12-03],
    "H30.1.15" => %w[2018-01-15],
    # A bare two-digit year could be 西暦 or 令和, so both readings come back.
    "26/12/03" => %w[2026-12-03 2044-12-03],
    "08年12月03日" => %w[2008-12-03 2026-12-03],
    # Nothing a rule can confirm.
    "12/03" => [],
    "2026/13/45" => [],
    "令和8年2月30日" => [],
    "ご利用ありがとうございます" => [],
    "" => [],
    nil => []
  }.freeze

  CASES.each do |printed, expected|
    test "reads #{printed.inspect} as #{expected.inspect}" do
      assert_equal expected, ReceiptExtraction::JapaneseDate.candidates(printed).map(&:iso8601)
    end
  end
end
