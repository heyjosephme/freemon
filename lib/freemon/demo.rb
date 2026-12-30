# frozen_string_literal: true

module Freemon
  # The public demo: a deployment started with DEMO_MODE that holds sample data
  # only. Visitors can add and edit freely; DemoResetJob wipes and rebuilds the
  # data every night. Uploads are off, so strangers can't store files.
  #
  # The sample data is also what development's seeds load. It follows today's
  # date (last year complete, this year up to last month), so it never goes stale.
  module Demo
    class NotDemoError < StandardError; end

    # Who the demo's book belongs to. Nobody signs in as them: every visitor is
    # simply given the book (Authentication#visit_demo).
    USER_EMAIL = "demo@freemon.localhost"
    BOOK_NAME = "フリーモン制作室"

    CLIENTS = { "株式会社テックコープ" => 550_000, "合同会社デザインラボ" => 220_000 }.freeze
    POWER_BILLS = [ 11_200, 10_400, 9_100, 7_800, 6_900, 8_300, 11_800, 12_600, 9_400, 7_600, 8_800, 10_900 ].freeze

    module_function

    def enabled? = Freemon::Mode.demo?

    # The one book every visitor shares. The demo's database holds nothing else.
    def book = Book.order(:id).first

    # Deletes everything, users and books included, and loads the seeds again.
    # Only ever in demo mode: bin/freemon runs the user's real books in
    # production too.
    def reset!
      raise NotDemoError, "Refusing to reset: this instance isn't running with DEMO_MODE" unless enabled?

      ApplicationRecord.transaction do
        ActiveStorage::Attachment.delete_all
        # The demo's database has no triggers on its history (Freemon::LedgerGuard), so this is allowed there and only there.
        [ LedgerVersion, ReceiptScanItem, ReceiptScan, DocumentLine, Document, Client, BusinessAddress, BankAccount, BusinessProfile,
          JournalEntryLine, JournalEntry, Expense, Revenue, Deduction, SalaryIncome, RecurringExpense, FiscalYear, Account,
          Session, Book, User ].each(&:delete_all)
        load Rails.root.join("db/seeds.rb")
      end
      ActiveStorage::Blob.unattached.find_each(&:purge)
      Rails.cache.clear
    end

    # The demo's user and book, filled with sample data.
    def seed
      user = User.create!(email_address: USER_EMAIL, password: SecureRandom.base58(32), verified_at: Time.current)
      user.books.create!(name: BOOK_NAME).tap { |book| seed_sample_data(book) }
    end

    def seed_sample_data(book, today: Date.current)
      last_year = book.fiscal_years.create!(year: today.year - 1)
      this_year = book.fiscal_years.create!(year: today.year, business_profit_target: 4_000_000)
      finished = ->(date) { date < today.beginning_of_month }
      seed_settings(book) # first: sales and expenses name the bank accounts
      seed_opening_balances(book, last_year)

      [ last_year, this_year ].each do |fiscal_year|
        fiscal_year.create_salary_income!(gross_salary: 3_000_000, tax_withheld: 75_000, social_insurance: 420_000)
        fiscal_year.deductions.create!(deduction_type: :kokumin_health, amount: 180_000)
        fiscal_year.deductions.create!(deduction_type: :kokumin_pension, amount: 100_200)
        seed_revenues(fiscal_year, finished, today)
        seed_expenses(fiscal_year, finished)
      end
      seed_assets(last_year)
      seed_recurring_expenses(book, last_year, finished)
      seed_documents(book, today)
    end

    # 期首残高: what the business had on January 1st of the first year, in its
    # two bank accounts (the book doesn't manage cash: `cash_managed` stays off), and the 売掛金 for the December before, which the
    # client paid that January (a hand-made entry: the sale itself predates the book).
    def seed_opening_balances(book, first_year)
      bank, net = book.bank_journal_accounts
      receivable = book.accounts.find_by!(code: "103")
      OpeningBalances.new(book).save(bank.id.to_s => "1200000", net.id.to_s => "330000", receivable.id.to_s => "550000")

      entry = first_year.journal_entries.build(date: Date.new(first_year.year, 1, 31), description: "前年12月分の入金: #{CLIENTS.keys.first}")
      entry.lines.build(account: bank, side: :debit, amount: 550_000)
      entry.lines.build(account: receivable, side: :credit, amount: 550_000)
      entry.save!
    end

    # The main client invoices every month-end and pays at the end of the next
    # month, into the main account; the second one every third month, paying
    # 45 days later into the other. What isn't due yet is still unreceived.
    def seed_revenues(fiscal_year, finished, today)
      bank, net = fiscal_year.book.bank_journal_accounts
      1.upto(12) do |month|
        CLIENTS.each_with_index do |(client_name, amount), index|
          date = index.zero? ? Date.new(fiscal_year.year, month, -1) : Date.new(fiscal_year.year, month, 15)
          next unless finished.(date) && (index.zero? || (month % 3).zero?)

          paid_on = index.zero? ? date.next_month.end_of_month : date + 45
          fiscal_year.revenues.create!(client_name:, amount:, date:, received_on: (paid_on if paid_on <= today),
                                       deposit_account: index.zero? ? bank : net)
        end
      end
    end

    # A mix of 支払元: the two bank accounts and the owner's own money or card
    # (事業主借). No 現金: a freelancer's book doesn't manage cash. Some name a
    # 支払先 (invented names, no real company) and some leave it blank.
    def seed_expenses(fiscal_year, finished)
      year = fiscal_year.year
      book = fiscal_year.book
      bank, net = book.bank_journal_accounts
      owner = book.owner_account
      [
        { description: "コワーキングスペース年額", amount: 180_000, category: :office, invoice_eligible: true, purchase_channel: :online, date: Date.new(year, 1, 10), payment_account: bank, payee: "ワークラウンジ青葉" },
        { description: "Adobe Creative Cloud", amount: 86_880, category: :software, invoice_eligible: true, purchase_channel: :online, date: Date.new(year, 2, 1), payment_account: net },
        { description: "技術書", amount: 12_000, category: :books, invoice_eligible: true, purchase_channel: :in_person, date: Date.new(year, 5, 15), payment_account: net, payee: "ほしぞら書房" },
        { description: "打ち合わせ カフェ代 (レシート)", amount: 2_400, category: :other, invoice_eligible: false, purchase_channel: :in_person, date: Date.new(year, 8, 20), payment_account: owner },
        { description: "取引先との会食", amount: 18_000, category: :entertainment, invoice_eligible: true, purchase_channel: :in_person, date: Date.new(year, 10, 3), payment_account: owner, payee: "割烹 うみねこ亭" }
      ].each do |attributes|
        fiscal_year.expenses.create!(attributes) if finished.(attributes[:date])
      end
    end

    # One of each kind the 減価償却 and 償却資産税 pages treat differently.
    def seed_assets(fiscal_year)
      year = fiscal_year.year
      bank, net = fiscal_year.book.bank_journal_accounts
      fiscal_year.expenses.create!(description: "MacBook Pro", amount: 298_000, category: :equipment, kind: :asset,
                                   accounting_method: :small_asset_special, useful_life: 4, business_ratio: 80,
                                   invoice_eligible: true, purchase_channel: :online, date: Date.new(year, 3, 1), payment_account: bank)
      fiscal_year.expenses.create!(description: "撮影機材一式", amount: 480_000, category: :equipment, kind: :asset,
                                   accounting_method: :normal_depreciation, useful_life: 5, business_ratio: 100,
                                   invoice_eligible: true, purchase_channel: :in_person, date: Date.new(year, 6, 10), payment_account: bank,
                                   payee: "カメラのひかり堂")
      fiscal_year.expenses.create!(description: "モニター", amount: 148_000, category: :equipment, kind: :asset,
                                   accounting_method: :lump_sum_3_year, business_ratio: 100,
                                   invoice_eligible: true, purchase_channel: :online, date: Date.new(year, 9, 5), payment_account: net)
    end

    # 定期経費: a fixed bill and a varying one, recorded through last month, so
    # this month's are waiting on the dashboard. The first is paid from the
    # second bank account; the other from whichever is the default.
    def seed_recurring_expenses(book, first_year, finished)
      start = Date.new(first_year.year, 1, 1)
      internet = book.recurring_expenses.create!(description: "インターネット回線", payee: "つばめ光ネット", amount: 6_000, category: :communication,
                                          business_ratio: 50, invoice_eligible: true, starts_on: start + 26,
                                          payment_account: book.bank_journal_accounts.second)
      power = book.recurring_expenses.create!(description: "電気代", category: :utilities, business_ratio: 30,
                                       invoice_eligible: true, starts_on: start + 25)

      0.upto(23) do |offset|
        month = start >> offset
        next unless finished.(month)

        internet.expense_for(month).save!
        power.expense_for(month, amount: POWER_BILLS[month.month - 1]).save!
      end
    end

    # 事業者情報: who the book is kept for, with one address and two bank
    # accounts, the first of which is the default.
    def seed_settings(book)
      book.create_business_profile!(trade_name: "フリーモン制作室", name: "山田 太郎", email: "taro@example.com",
                                    registration_number: "T1234567890123", registered_on: Date.new(2023, 10, 1))
      book.business_addresses.create!(postal_code: "150-0001", address: "東京都渋谷区神宮前1-2-3")
      book.bank_accounts.create!(label: "事業用", bank_name: "サンプル銀行", branch: "渋谷支店", number: "1234567", holder: "ヤマダ タロウ")
      book.bank_accounts.create!(label: "ネット銀行", bank_name: "サンプルネット銀行", branch: "本店", number: "7654321", holder: "ヤマダ タロウ")
    end

    # 請求書・領収書: the two clients, last month's 請求書 to the main client
    # (issued, and linked to that month's sale) and a draft for this month.
    def seed_documents(book, today)
      main, second = CLIENTS.keys.map { |name| book.clients.create!(name:, postal_code: "100-0005", address: "東京都千代田区丸の内1-1-1") }
      last_month = today.prev_month.end_of_month

      invoice = book.documents.new(client: main, issued_on: last_month, due_on: last_month.next_month.end_of_month,
                             subject: "開発業務委託 (#{last_month.month}月分)")
      invoice.lines.build(description: "開発業務委託", unit_price: 500_000)
      invoice.save!
      invoice.issue!
      invoice.update!(revenue: book.revenues.find_by(client_name: main.name, date: last_month))

      draft = book.documents.new(client: second, issued_on: today, subject: "ロゴデザイン")
      draft.lines.build(description: "ロゴデザイン制作", unit_price: 180_000)
      draft.lines.build(description: "修正対応 (時間)", quantity: 2.5, unit_price: 8_000)
      draft.save!
    end
  end
end
