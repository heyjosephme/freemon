# frozen_string_literal: true

module ReceiptExtraction
  # Stage 3: deterministic rules over one extracted receipt. No second model.
  # Every field gets its own verdict, so a person only looks at the doubtful ones:
  #
  #   ok       nothing wrong found
  #   suspect  a rule failed; the reason says which
  #   missing  the model returned null (it couldn't read it, or it isn't printed)
  #
  # The result is a Hash of field => { "status", "reason" }, with string keys
  # because it's stored as JSON. `tax_lines` is judged as a whole, and
  # `duplicate` isn't a field of the receipt but a warning about the books.
  class Checker
    FIELDS = %w[date vendor_name registration_number total tax_lines payment_method description duplicate].freeze
    TAX_TOLERANCE = 2 # yen: shops round each rate's tax up, down or to nearest
    MAX_AGE_YEARS = 3
    REGISTRATION_NUMBER = /\AT\d{13}\z/
    RATES = { "10" => 10, "8" => 8 }.freeze

    def self.call(...) = new(...).call

    # `book` is whose receipt it is: `duplicate` looks at that book's expenses
    # and no one else's. Without a book, or with duplicates: false, the lookup
    # is left out (the eval harness has no real books to compare with).
    def initialize(receipt, book: nil, today: Date.current, duplicates: true)
      @receipt = receipt
      @book = book
      @today = today
      @duplicates = duplicates
    end

    def call
      {
        "date" => date,
        "vendor_name" => presence("vendor_name"),
        "registration_number" => registration_number,
        "total" => total,
        "tax_lines" => tax_lines,
        "payment_method" => presence("payment_method"),
        "description" => presence("description"),
        "duplicate" => duplicate
      }
    end

    private

    def ok = { "status" => "ok", "reason" => nil }
    def suspect(reason) = { "status" => "suspect", "reason" => reason }
    def missing(reason = "読み取れませんでした") = { "status" => "missing", "reason" => reason }

    def presence(field) = @receipt[field].to_s.strip.empty? ? missing : ok

    def parsed_date
      Date.iso8601(@receipt["date"]) if @receipt["date"].is_a?(String)
    rescue Date::Error
      nil
    end

    def positive_total
      total = @receipt["total"]
      total if total.is_a?(Integer) && total.positive?
    end

    def date
      return missing if @receipt["date"].nil?
      date = parsed_date or return suspect("日付として読めません: #{@receipt["date"]}")

      printed = @receipt["date_text"]
      return suspect("印字された日付がなく、照合できません") if printed.to_s.strip.empty?
      readings = JapaneseDate.candidates(printed)
      return suspect("印字「#{printed}」を日付として解釈できません") if readings.empty?
      return suspect("印字「#{printed}」は #{readings.map(&:iso8601).join(" または ")} と読めます") unless readings.include?(date)
      return suspect("未来の日付です") if date > @today
      return suspect("#{MAX_AGE_YEARS}年以上前の日付です") if date < @today.prev_year(MAX_AGE_YEARS)

      ok
    end

    def registration_number
      number = @receipt["registration_number"]
      return missing("登録番号の記載なし、または読み取れませんでした") if number.to_s.strip.empty?

      normalized = number.unicode_normalize(:nfkc).gsub(/[\s\-]/, "").upcase
      normalized.match?(REGISTRATION_NUMBER) ? ok : suspect("T＋数字13桁ではありません")
    end

    def total
      total = @receipt["total"]
      return missing if total.nil?
      return suspect("正の整数ではありません: #{total}") unless positive_total

      printed = @receipt["total_text"]
      return suspect("印字された金額がなく、照合できません") if printed.to_s.strip.empty?
      # The first number in the text, so "¥3,520 (内税 ¥320)" still reads 3520.
      digits = printed.unicode_normalize(:nfkc)[/\d[\d,]*/].to_s.delete(",")
      return suspect("印字「#{printed}」は #{digits.presence || "金額として読めません"} と読めます") unless digits == total.to_s

      ok
    end

    def tax_lines
      lines = @receipt["tax_lines"]
      return missing("税率ごとの内訳の記載なし") if lines.blank?

      problems = []
      rates = lines.map { |line| line["rate"] }
      problems << "同じ税率が複数あります" if rates.uniq.size < rates.size

      lines.each do |line|
        label = line["rate"] == "none" ? "対象外" : "#{line["rate"]}%"
        amount, tax = line.values_at("amount", "tax")
        if amount.nil?
          problems << "#{label}の対象額が読み取れていません"
        elsif !amount.is_a?(Integer) || amount.negative?
          problems << "#{label}の対象額が不正です: #{amount}"
        elsif (percent = RATES[line["rate"]])
          problems << tax_problem(label, amount, tax, percent) if tax
        elsif tax.to_i != 0
          problems << "対象外なのに消費税 ¥#{tax} があります"
        end
      end

      amounts = lines.map { |line| line["amount"] }
      if positive_total && amounts.all?(Integer) && amounts.sum != positive_total
        problems << "内訳の合計 ¥#{amounts.sum} が合計 ¥#{positive_total} と一致しません"
      end

      problems.compact.empty? ? ok : suspect(problems.compact.join("、"))
    end

    # Tax-inclusive amount × rate / (100 + rate), give or take rounding.
    def tax_problem(label, amount, tax, percent)
      expected = amount * percent / (100 + percent)
      return if (tax - expected).abs <= TAX_TOLERANCE

      hint = (tax - amount * percent / 100).abs <= TAX_TOLERANCE ? "（対象額が税抜の可能性）" : ""
      "#{label}の消費税 ¥#{tax} が対象額 ¥#{amount} と合いません（税込なら約 ¥#{expected}）#{hint}"
    end

    def duplicate
      date = parsed_date
      return ok unless @duplicates && @book && date && positive_total

      ids = @book.expenses.where(date: date, amount: positive_total).pluck(:id)
      ids.empty? ? ok : suspect("同じ日付・金額の経費が登録済みです (Expense ##{ids.join(", #")})")
    end
  end
end
