# frozen_string_literal: true

require "test_helper"

class MonthShiftTest < ActiveSupport::TestCase
  test "month references in the explicit forms move on a month" do
    {
      "開発業務委託 (11月分)" => "開発業務委託 (12月分)",
      "12月分 保守費用" => "1月分 保守費用",
      "2026年11月 稼働分" => "2026年12月 稼働分",
      "2026年12月分 開発費" => "2027年1月分 開発費", # the year rolls over, and 分 doesn't advance it twice
      "2026年12月" => "2027年1月",
      "9月度 顧問料" => "10月度 顧問料",
      "12月度" => "1月度",
      "2026年1月分〜2026年2月分" => "2026年2月分〜2026年3月分",
      "１１月分 デザイン費" => "１２月分 デザイン費", # full-width digits stay full-width
      "２０２６年１２月分" => "２０２７年１月分",
      "03月分" => "04月分",
      "2026年09月" => "2026年10月"
    }.each do |text, advanced|
      assert_equal advanced, MonthShift.text(text), text
    end
  end

  test "every other 月 is left as written" do
    [ "3月末納品", "納期: 12月20日", "6か月保守", "3ヶ月分の保守", "月額利用料", "毎月分", "13月分", "0月度",
      "令和8年12月分", "26年11月分", "第2四半期", "2026年", "ウェブサイト制作", "" ].each do |text|
      assert_equal text, MonthShift.text(text), text
    end
    assert_nil MonthShift.text(nil)
  end

  test "a date moves a month later, and a month-end date stays at month-end" do
    { Date.new(2030, 7, 15) => Date.new(2030, 8, 15), Date.new(2030, 9, 30) => Date.new(2030, 10, 31),
      Date.new(2030, 1, 31) => Date.new(2030, 2, 28), Date.new(2030, 12, 31) => Date.new(2031, 1, 31) }.each do |date, later|
      assert_equal later, MonthShift.date(date), date
    end
  end
end
