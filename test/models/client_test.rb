# frozen_string_literal: true

require "test_helper"

class ClientTest < ActiveSupport::TestCase
  test "支払条件 gives the due date for an issue date" do
    mid_month = Date.new(2030, 1, 15)
    month_end = Date.new(2030, 1, 31)
    {
      end_of_month: [ Date.new(2030, 1, 31), Date.new(2030, 1, 31) ],
      end_of_next_month: [ Date.new(2030, 2, 28), Date.new(2030, 2, 28) ],
      end_of_month_after_next: [ Date.new(2030, 3, 31), Date.new(2030, 3, 31) ],
      net_30: [ Date.new(2030, 2, 14), Date.new(2030, 3, 2) ] # 1/31 + 30 days runs past February
    }.each do |terms, (from_mid_month, from_month_end)|
      client = book.clients.new(name: "A", payment_terms: terms)
      assert_equal from_mid_month, client.due_date_for(mid_month), terms
      assert_equal from_month_end, client.due_date_for(month_end), terms
    end
  end

  test "支払条件 crosses the year end, and without any there is no due date" do
    assert_equal Date.new(2031, 1, 31), book.clients.new(payment_terms: :end_of_next_month).due_date_for(Date.new(2030, 12, 10))
    assert_equal Date.new(2031, 2, 28), book.clients.new(payment_terms: :end_of_month_after_next).due_date_for(Date.new(2030, 12, 31))
    assert_nil book.clients.new.due_date_for(Date.new(2030, 1, 15))
    assert_nil book.clients.new(payment_terms: "").payment_terms # the form's 指定なし
  end
end
