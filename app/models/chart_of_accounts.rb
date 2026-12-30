# frozen_string_literal: true

# The 勘定科目 every book starts with. Each book has its own copy, so one
# book's additions and renames never show up in another's. JournalEntrySync
# posts to these by code.
#
# The names are bookkeeping data and stay Japanese. Each is an entry of the
# glossary (config/glossary.yml), which is where its English comes from, both
# for the name_en a new book's accounts are given and for what Account#label
# shows.
module ChartOfAccounts
  DEFAULTS = [
    # 資産 (Assets)
    { code: "101", name: "現金", account_type: :asset },
    { code: "102", name: "普通預金", account_type: :asset },
    { code: "103", name: "売掛金", account_type: :asset },
    { code: "150", name: "工具器具備品", account_type: :asset },
    { code: "151", name: "一括償却資産", account_type: :asset },
    { code: "152", name: "ソフトウェア", account_type: :asset },
    { code: "190", name: "事業主貸", account_type: :asset },

    # 負債 (Liabilities)
    { code: "201", name: "買掛金", account_type: :liability },
    { code: "202", name: "未払金", account_type: :liability },
    { code: "290", name: "事業主借", account_type: :liability },

    # 資本 (Equity): what the opening entry (開始仕訳) balances against
    { code: "300", name: "元入金", account_type: :equity },

    # 収益 (Revenue)
    { code: "401", name: "売上高", account_type: :revenue },

    # 費用 (Expenses)
    { code: "501", name: "租税公課", account_type: :expense },
    { code: "502", name: "旅費交通費", account_type: :expense },
    { code: "503", name: "通信費", account_type: :expense },
    { code: "504", name: "消耗品費", account_type: :expense },
    { code: "505", name: "地代家賃", account_type: :expense },
    { code: "506", name: "水道光熱費", account_type: :expense },
    { code: "507", name: "新聞図書費", account_type: :expense },
    { code: "508", name: "支払手数料", account_type: :expense },
    { code: "509", name: "外注費", account_type: :expense },
    { code: "510", name: "雑費", account_type: :expense },
    { code: "511", name: "減価償却費", account_type: :expense },
    { code: "512", name: "接待交際費", account_type: :expense }
  ].freeze

  # Adds the default accounts the book doesn't have yet. A new book gets them
  # all; running it again changes nothing.
  def self.seed(book)
    existing = book.accounts.pluck(:code)
    LedgerHistory.caused_by(book, "created") do # the history puts them down to the book
      DEFAULTS.reject { |attributes| existing.include?(attributes[:code]) }.each do |attributes|
        english = Freemon::Glossary.by_original.fetch(attributes[:name]).translation(:en)
        book.accounts.create!(attributes.merge(name_en: english, system_default: true))
      end
    end
  end

  # Whether an account is still one of these, by code and name: a renamed
  # account is the user's own.
  def self.standard?(code, name) = STANDARD_NAMES[code] == name

  STANDARD_NAMES = DEFAULTS.to_h { |attributes| [ attributes[:code], attributes[:name] ] }.freeze
end
