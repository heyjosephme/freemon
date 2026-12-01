# frozen_string_literal: true

# === Chart of Accounts (勘定科目) ===
default_accounts = [
  # 資産 (Assets)
  { code: "101", name: "現金", name_en: "Cash", account_type: :asset },
  { code: "102", name: "普通預金", name_en: "Bank Savings", account_type: :asset },
  { code: "103", name: "売掛金", name_en: "Accounts Receivable", account_type: :asset },
  { code: "150", name: "工具器具備品", name_en: "Tools & Equipment", account_type: :asset },
  { code: "151", name: "一括償却資産", name_en: "Lump-sum Depreciable Assets", account_type: :asset },
  { code: "152", name: "ソフトウェア", name_en: "Software", account_type: :asset },
  { code: "190", name: "事業主貸", name_en: "Owner Drawings", account_type: :asset },

  # 負債 (Liabilities)
  { code: "201", name: "買掛金", name_en: "Accounts Payable", account_type: :liability },
  { code: "202", name: "未払金", name_en: "Accrued Expenses", account_type: :liability },
  { code: "290", name: "事業主借", name_en: "Owner Investment", account_type: :liability },

  # 収益 (Revenue)
  { code: "401", name: "売上高", name_en: "Sales", account_type: :revenue },

  # 費用 (Expenses)
  { code: "501", name: "租税公課", name_en: "Taxes & Public Charges", account_type: :expense },
  { code: "502", name: "旅費交通費", name_en: "Transportation", account_type: :expense },
  { code: "503", name: "通信費", name_en: "Communication", account_type: :expense },
  { code: "504", name: "消耗品費", name_en: "Supplies/Equipment", account_type: :expense },
  { code: "505", name: "地代家賃", name_en: "Rent", account_type: :expense },
  { code: "506", name: "水道光熱費", name_en: "Utilities", account_type: :expense },
  { code: "507", name: "新聞図書費", name_en: "Books/Subscriptions", account_type: :expense },
  { code: "508", name: "支払手数料", name_en: "Fees/Commission", account_type: :expense },
  { code: "509", name: "外注費", name_en: "Outsourcing", account_type: :expense },
  { code: "510", name: "雑費", name_en: "Miscellaneous", account_type: :expense },
  { code: "511", name: "減価償却費", name_en: "Depreciation", account_type: :expense },
  { code: "512", name: "接待交際費", name_en: "Entertainment", account_type: :expense }
]

default_accounts.each do |attrs|
  Account.find_or_create_by!(code: attrs[:code]) do |a|
    a.name = attrs[:name]
    a.name_en = attrs[:name_en]
    a.account_type = attrs[:account_type]
    a.system_default = true
  end
end

# === Sample data (development, and the public demo) ===
Freemon::Demo.seed_sample_data if (Rails.env.development? || Freemon::Demo.enabled?) && FiscalYear.none?
