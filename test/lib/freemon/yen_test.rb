# frozen_string_literal: true

require "test_helper"

class Freemon::YenTest < ActiveSupport::TestCase
  test "an amount is written with the yen sign and thousands separators" do
    assert_equal "¥0", Freemon::Yen.format(0)
    assert_equal "¥999", Freemon::Yen.format(999)
    assert_equal "¥1,000", Freemon::Yen.format(1_000)
    assert_equal "¥1,234,567", Freemon::Yen.format(1_234_567)
  end

  test "the minus sign of a negative amount comes before the yen sign" do
    assert_equal "-¥1,234", Freemon::Yen.format(-1_234)
  end

  test "the interface language doesn't change it" do
    I18n.with_locale(:en) { assert_equal "¥1,234,567", Freemon::Yen.format(1_234_567) }
  end
end
