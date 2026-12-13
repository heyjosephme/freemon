# frozen_string_literal: true

# Revenues from a CSV with the columns 日付,取引先,金額 (tax-included), and
# optionally 源泉徴収 (the tax the client withheld; blank means none):
#
#   日付,取引先,金額,源泉徴収
#   2026-07-31,株式会社テックコープ,"¥550,000",51050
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
    withholding_tax: { names: [ "源泉徴収", "源泉徴収税額", "源泉", "withholding", "withholding_tax" ] }
  }.freeze

  def describe(row)
    withheld = " (源泉徴収 #{yen(row[:withholding_tax])})" if row[:withholding_tax].to_i.positive?
    format("%s  %12s  %s%s", row[:date], yen(row[:amount]), row[:client_name], withheld)
  end

  private

  def attributes_for(values, errors)
    {
      date: date_value(values[:date], errors),
      client_name: text_value(values[:client_name], "取引先", errors),
      amount: amount_value(values[:amount], errors),
      withholding_tax: withholding_value(values[:withholding_tax], errors)
    }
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
