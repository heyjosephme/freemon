# frozen_string_literal: true

# One person's book with one of everything in it, for the tests that set two
# people side by side. Everything a page could print carries `marker`, so a
# page that shows somebody else's records can be caught by looking for theirs.
# Both worlds use the same year, account codes and document numbers on purpose.
class BookWorld
  YEAR = 2099
  NUMBERED = Struct.new(:id)
  PDF = "%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\n"

  attr_reader :marker, :user, :book, :fiscal_year, :earlier_year, :revenue, :expense, :asset, :deduction, :salary_income,
              :journal_entry, :account, :recurring_expense, :client, :business_profile, :business_address, :bank_account, :document, :issued_document,
              :receipt_scan

  # Everything money touches points into the same book: the sale is received
  # into its bank account and the expense paid from it (set once the bank
  # account exists, in build_billing), and the earlier year has opening balances.
  def initialize(test, marker:)
    @marker = marker
    @user = test.create_user(email_address: "#{marker.unicode_normalize(:nfkd).gsub(/[^a-z0-9]/i, "").presence || SecureRandom.hex(4)}-#{SecureRandom.hex(3)}@example.com")
    @book = test.create_book(user: @user, name: "#{marker}の帳簿")
    # 伝票番号 are counted per book, so two worlds would share them. Each starts its count somewhere of its
    # own, so that a number of one is a number the other doesn't have (and a 404 there).
    @book.update_columns(next_entry_number: @book.id * 1_000)
    build_years
    build_journal
    build_recurring
    build_billing
    build_scans
  end

  # The record a route's path parameter stands for: the parents by name, and
  # :id by controller.
  def record_for(controller, part)
    case part
    when :fiscal_year_id then fiscal_year
    when :expense_id then expense
    when :revenue_id then revenue
    else
      { "fiscal_years" => fiscal_year, "revenues" => revenue, "expenses" => expense, "deductions" => deduction,
        "journal_entries" => journal_entry, "accounts" => account, "recurring_expenses" => recurring_expense,
        # By 伝票番号, which is the book's own count: see `initialize` for why no two worlds share one.
        "journal_histories" => NUMBERED.new(journal_entry.number),
        # A document of the manual: nobody's record, and the same for everyone.
        "manuals" => NUMBERED.new("operations"),
        "clients" => client, "documents" => document, "books" => book,
        "business_addresses" => business_address, "bank_accounts" => bank_account,
        "expense_receipts" => expense.receipts.first, "revenue_invoices" => revenue.invoices.first }.fetch(controller)
    end
  end

  # Everything in the book, as plain data: equal before and after means nobody touched it.
  def fingerprint
    tables = {
      fiscal_years: book.fiscal_years, revenues: book.revenues, expenses: book.expenses, journal_entries: book.journal_entries,
      deductions: Deduction.where(fiscal_year: book.fiscal_years), salary_incomes: SalaryIncome.where(fiscal_year: book.fiscal_years),
      journal_entry_lines: JournalEntryLine.where(journal_entry: book.journal_entries),
      accounts: book.accounts, recurring_expenses: book.recurring_expenses, clients: book.clients, documents: book.documents,
      document_lines: DocumentLine.where(document: book.documents), business_profiles: BusinessProfile.where(book: book),
      business_addresses: book.business_addresses, bank_accounts: book.bank_accounts,
      receipt_scans: book.receipt_scans, books: Book.where(id: book.id), users: User.where(id: user.id)
    }
    attachments = ActiveStorage::Attachment.where(record: book.expenses).or(ActiveStorage::Attachment.where(record: book.revenues))
                                           .or(ActiveStorage::Attachment.where(record: book.documents))
    tables.transform_values { |rows| rows.order(:id).map(&:attributes) }.merge(attachments: attachments.order(:id).map(&:attributes))
  end

  private

  def build_years
    @earlier_year = book.fiscal_years.create!(year: YEAR - 1)
    @fiscal_year = book.fiscal_years.create!(year: YEAR)
    @revenue = fiscal_year.revenues.create!(client_name: "#{marker}商事", amount: 550_000, date: Date.new(YEAR, 3, 31))
    revenue.invoices.attach(io: StringIO.new(PDF), filename: "#{marker}-invoice.pdf", content_type: "application/pdf")
    @expense = fiscal_year.expenses.create!(description: "#{marker}の文房具", amount: 3_300, date: Date.new(YEAR, 4, 10))
    expense.receipts.attach(io: StringIO.new(PDF), filename: "#{marker}-receipt.pdf", content_type: "application/pdf")
    @deduction = fiscal_year.deductions.create!(deduction_type: :kokumin_pension, amount: 199_320)
    @salary_income = fiscal_year.create_salary_income!(gross_salary: 3_000_000, tax_withheld: 75_000, social_insurance: 420_000)
  end

  def build_journal
    # Depreciated over five years, so it posts an entry to each year of the book.
    @asset = earlier_year.expenses.create!(description: "#{marker}のカメラ", amount: 480_000, kind: :asset, accounting_method: :normal_depreciation,
                                           useful_life: 5, category: :equipment, date: Date.new(YEAR - 1, 6, 10))
    @account = book.accounts.create!(code: "599", name: "#{marker}費", account_type: :expense)
    @journal_entry = fiscal_year.journal_entries.build(date: Date.new(YEAR, 5, 1), description: "#{marker}の手入力仕訳")
    journal_entry.lines.build(account: account, side: :debit, amount: 7_700)
    journal_entry.lines.build(account: book.accounts.find_by!(code: "101"), side: :credit, amount: 7_700)
    journal_entry.save!
  end

  def build_recurring
    @recurring_expense = book.recurring_expenses.create!(description: "#{marker}の家賃", amount: 80_000, category: :office,
                                                         starts_on: Date.new(YEAR, 1, 27))
  end

  def build_billing
    @business_profile = book.create_business_profile!(trade_name: "#{marker}事務所", name: "#{marker} 太郎")
    @business_address = book.business_addresses.create!(label: "#{marker}の自宅", address: "#{marker}県#{marker}市1-2-3")
    @bank_account = book.bank_accounts.create!(label: "#{marker}の口座", bank_name: "#{marker}銀行", number: "1234567", holder: "#{marker} タロウ")
    revenue.update!(received_on: Date.new(YEAR, 4, 30), deposit_account: bank_account.account)
    expense.update!(payment_account: bank_account.account)
    recurring_expense.update!(payment_account: bank_account.account)
    OpeningBalances.new(book).save(bank_account.account.id.to_s => "1000000")
    @client = book.clients.create!(name: "#{marker}株式会社")
    @issued_document = new_document("#{marker}への請求 (4月分)", Date.new(YEAR, 4, 30)).tap(&:save!).tap(&:issue!) # INV-2099-001
    @document = new_document("#{marker}への請求 (5月分)", Date.new(YEAR, 5, 31)).tap(&:save!)                     # INV-2099-002, a draft
  end

  def build_scans
    @receipt_scan = book.receipt_scans.new(original_filename: "#{marker}.pdf", content_type: "application/pdf", byte_size: PDF.bytesize,
                                           sha256: Digest::SHA256.hexdigest(PDF), status: :extracted)
    receipt_scan.items.build(position: 0, extracted: { "vendor_name" => "#{marker}堂" }, checks: {}, expense: expense)
    receipt_scan.original.attach(io: StringIO.new(PDF), filename: "#{marker}.pdf", content_type: "application/pdf")
    receipt_scan.save!
  end

  def new_document(subject, issued_on)
    book.documents.new(client: client, issued_on: issued_on, subject: subject).tap do |document|
      document.lines.build(description: "#{marker}の作業", quantity: 10, unit_price: 5_000)
    end
  end
end
