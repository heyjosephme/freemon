# frozen_string_literal: true

# Revenues from a CSV with the columns 日付,取引先,金額 (tax-included), and
# optionally 源泉徴収 (the tax the client withheld; blank means none) and
# 入金日 (the day it was paid):
#
#   日付,取引先,金額,源泉徴収,入金日
#   2026-07-31,株式会社テックコープ,"¥550,000",51050,2026-08-31
#
# Without an 入金日 column every row counts as received on its own date. With
# one, a blank cell is a sale that hasn't been paid yet (売掛金). Receipts go
# into the book's default bank account.
#
# A row is a duplicate by date, client and amount, whatever its 源泉徴収.
# See CsvImport for how files are read and saved.
class RevenueImport < CsvImport
  MODEL = Revenue
  IDENTITY = %i[date client_name amount].freeze
  COLUMNS = {
    date: { names: [ "日付", "date" ], required: true },
    client_name: { names: [ "取引先", "取引先名", "client", "client_name" ], required: true },
    amount: { names: [ "金額", "金額(税込)", "amount" ], required: true },
    withholding_tax: { names: [ "源泉徴収", "源泉徴収税額", "源泉", "withholding", "withholding_tax" ] },
    received_on: { names: [ "入金日", "入金", "received", "received_on" ] }
  }.freeze

  def describe(row)
    withheld = " (源泉徴収 #{yen(row[:withholding_tax])})" if row[:withholding_tax].to_i.positive?
    receipt = if row[:received_on].nil? then " (未入金)"
    elsif row[:received_on] != row[:date] then " (入金 #{row[:received_on]})"
    end
    format("%s  %12s  %s%s%s", row[:date], yen(row[:amount]), row[:client_name], withheld, receipt)
  end

  private

  def attributes_for(values, errors)
    date = date_value(values[:date], errors)
    {
      date: date,
      client_name: text_value(values[:client_name], "取引先", errors),
      amount: amount_value(values[:amount], errors),
      withholding_tax: withholding_value(values[:withholding_tax], errors),
      received_on: received_value(values[:received_on], date, errors),
      deposit_account: @book.default_deposit_account
    }
  end

  # No column: received on the day of the sale. A blank cell: not received yet.
  def received_value(text, date, errors)
    return date if text.nil?
    return nil if normalize(text).empty?

    problems = []
    received = date_value(text, problems)
    errors << "入金日が読めません: #{text.inspect}" if problems.any?
    received
  end

  # Absent column or blank cell: nothing withheld.
  def withholding_value(text, errors)
    digits = normalize(text).gsub(/[¥\\,円[:space:]]/, "")
    return 0 if digits.empty?
    return digits.to_i if digits.match?(/\A\d+\z/)

    errors << "源泉徴収が読めません: #{text.inspect}"
    nil
  end
end
