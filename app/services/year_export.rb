# frozen_string_literal: true

require "csv"

# データのダウンロード: one ZIP of a fiscal year's records, to hand to someone
# who doesn't use the app (a tax accountant, say). Four CSV lists and the
# stored files, byte for byte:
#
#   経費.csv              one row per expense of the year (never one per file)
#   売上.csv              one row per sale of the year
#   請求書・領収書.csv     the book's documents issued in that calendar year, void ones too, no drafts
#   仕訳帳.csv            one row per journal line, in order
#   経費/ 売上/ 請求書・領収書/   the files, each named in its row's ファイル column
#
# Everything in it is Japanese whatever language the interface is in: names,
# headers and values are a file format, and where the CSV import has a name
# for something (ExpenseImport, RevenueImport) this uses it.
#
# It takes the year it is given and reads nothing else: every record comes
# from that year or its book. `files: false` (the demo, which stores none)
# leaves the folders out.
#
# Files are copied in chunks and not compressed again (photos and PDFs already
# are), and the ZIP is written to a temp file, never held in memory.
class YearExport
  EXPENSES = "経費"
  REVENUES = "売上"
  DOCUMENTS = "請求書・領収書"
  JOURNAL = "仕訳帳"
  CSVS = [ EXPENSES, REVENUES, DOCUMENTS, JOURNAL ].map { |name| "#{name}.csv" }.freeze

  # In the ファイル column, for a file the record has but the disk doesn't.
  MISSING = "（ファイルが見つかりません）"
  TEMP_PREFIX = "freemon-export"

  EXPENSE_HEADERS = %w[ID 日付 支払先 内容 金額 カテゴリ 按分率 今年の経費計上額 支払元 インボイス 購入方法 区分 償却方法 耐用年数 ファイル].freeze
  REVENUE_HEADERS = %w[ID 日付 取引先 金額 源泉徴収 入金日 入金先 請求書番号 ファイル].freeze
  DOCUMENT_HEADERS = %w[種類 番号 発行日 取引日 取引先 金額 源泉徴収 状態 ファイル].freeze
  JOURNAL_HEADERS = %w[仕訳ID 日付 摘要 借方科目 借方金額 貸方科目 貸方金額].freeze

  # Values as the CSV import reads them.
  INVOICE = { true => "あり", false => "なし" }.freeze
  CHANNELS = { "in_person" => "店頭・対面", "online" => "オンライン" }.freeze
  KINDS = { "ordinary" => "経費", "asset" => "資産" }.freeze
  METHODS = { "immediate_expense" => "全額経費", "lump_sum_3_year" => "一括償却資産",
              "small_asset_special" => "少額減価償却資産の特例", "normal_depreciation" => "定額法" }.freeze

  BOM = "\uFEFF"
  # A cell Excel would run as a formula.
  FORMULA = /\A[=+\-@\t\r]/
  # Not allowed in a file name on Windows or macOS, or invisible (control and format characters).
  UNSAFE = %r{[\\/:*?"<>|\p{Cc}\p{Cf}]}
  COPY_CHUNK = 256.kilobytes
  NAME_LENGTH = 40
  EXTENSION = /\A\.[a-z0-9]{1,8}\z/

  # What the page says the ZIP holds.
  Summary = Data.define(:expenses, :revenues, :documents, :journal_entries, :expense_files, :revenue_files, :document_files,
                        :without_payee, :receipts_missing, :carried_depreciation) do
    def files = expense_files + revenue_files + document_files
  end

  # One stored file and where it goes in the ZIP; `blob` is nil when the disk doesn't have it.
  Stored = Data.define(:path, :blob)

  def initialize(fiscal_year, files: true)
    @fiscal_year = fiscal_year
    @book = fiscal_year.book
    @files = files
  end

  def filename = "freemon-#{@fiscal_year.year}.zip"

  def summary
    Summary.new(
      expenses: expenses.size, revenues: revenues.size, documents: documents.size, journal_entries: journal_entries.size,
      expense_files: file_count(expenses, :receipts), revenue_files: file_count(revenues, :invoices),
      document_files: @files ? documents.count { |document| document.pdf.attached? } : 0,
      without_payee: expenses.count { |expense| expense.payee.nil? },
      receipts_missing: expenses.count(&:receipt_missing?),
      # As the expense list's footer: what earlier years' assets depreciate this year, which has no row here.
      carried_depreciation: [ @fiscal_year.total_expenses - expenses.sum(&:deduction_this_year), 0 ].max
    )
  end

  # The ZIP as an open file that is already gone from the disk: it takes no
  # name with it, and its space is given back when it is closed, however the
  # sending ends. If building fails, the temp file is removed here.
  def to_io
    path = Tempfile.create([ TEMP_PREFIX, ".zip" ]).tap(&:close).path
    write(path)
    File.open(path, "rb")
  ensure
    FileUtils.rm_f(path) if path
  end

  # Writes the ZIP to `path`.
  def write(path)
    I18n.with_locale(:ja) do
      plan_files
      Zip::OutputStream.open(path) do |zip|
        lists.each do |name, rows|
          zip.put_next_entry("#{name}.csv")
          zip.write(csv(rows))
        end
        @stored.each do |file|
          next unless file.blob

          # Stored, not deflated: a JPEG or PDF doesn't get smaller, and it would cost the time.
          zip.put_next_entry(file.path, nil, nil, Zip::Entry::STORED)
          copy(file.blob, zip)
        end
      end
    end
  end

  private

  def expenses = @expenses ||= @fiscal_year.expenses.with_attached_receipts.includes(:payment_account).order(:date, :id).to_a

  def revenues = @revenues ||= @fiscal_year.revenues.with_attached_invoices.includes(:deposit_account, :document).order(:date, :id).to_a

  def documents
    @documents ||= @book.documents.where(issued_on: Date.new(@fiscal_year.year).all_year, status: %i[issued void])
                        .with_attached_pdf.includes(:lines).order(:issued_on, :id).to_a
  end

  def journal_entries = @journal_entries ||= @fiscal_year.journal_entries.includes(lines: :account).order(:date, :created_at, :id).to_a

  def file_count(records, name) = @files ? records.sum { |record| record.public_send(name).size } : 0

  def lists
    { EXPENSES => [ EXPENSE_HEADERS, *expenses.map { |expense| expense_row(expense) } ],
      REVENUES => [ REVENUE_HEADERS, *revenues.map { |revenue| revenue_row(revenue) } ],
      DOCUMENTS => [ DOCUMENT_HEADERS, *documents.map { |document| document_row(document) } ],
      JOURNAL => [ JOURNAL_HEADERS, *journal_entries.flat_map { |entry| journal_rows(entry) } ] }
  end

  def expense_row(expense)
    [ expense.id, expense.date, expense.payee, expense.description, expense.amount, Expense.category_name(expense.category),
      expense.business_ratio, expense.deduction_this_year, account_name(expense.payment_account), INVOICE[expense.invoice_eligible],
      CHANNELS.fetch(expense.purchase_channel), KINDS.fetch(expense.kind), METHODS[expense.accounting_method], expense.useful_life,
      file_cell(expense) ]
  end

  def revenue_row(revenue)
    [ revenue.id, revenue.date, revenue.client_name, revenue.amount, revenue.withholding_tax, revenue.received_on,
      (account_name(revenue.deposit_account) if revenue.received_on), revenue.document&.number, file_cell(revenue) ]
  end

  def document_row(document)
    totals = document.totals
    [ document.printed_kind, document.number, document.issued_on, document.transacted_on, document.recipient.name,
      totals.total, totals.withholding_tax, document.status_label, file_cell(document) ]
  end

  # A line each, the debit columns or the credit columns filled.
  def journal_rows(entry)
    entry.lines.sort_by { |line| [ line.debit? ? 0 : 1, line.id ] }.map do |line|
      [ entry.id, entry.date, entry.description, *(line.debit? ? [ line.account.name, line.amount, nil, nil ] : [ nil, nil, line.account.name, line.amount ]) ]
    end
  end

  # 支払元 / 入金先 as the journal names the account; a record that names none posts to the plain 普通預金.
  def account_name(account) = (account || plain_deposits)&.name

  def plain_deposits = @plain_deposits ||= @book.accounts.find_by(code: JournalEntrySync::BANK)

  # --- the files

  # Decides every file's place before anything is written, so the lists can name them.
  def plan_files
    @stored = []
    @taken = Set.new
    @cells = {}
    return unless @files

    expenses.each { |expense| plan_attachments(expense, expense.receipts, EXPENSES, expense.date, expense.amount, expense.payee) }
    revenues.each { |revenue| plan_attachments(revenue, revenue.invoices, REVENUES, revenue.date, revenue.amount, revenue.client_name) }
    documents.each do |document|
      base = [ document.issued_on.iso8601, document.totals.total, clean(document.recipient.name), document.printed_kind, clean(document.number) ]
      # An issued document always has its PDF; one without is reported like a file the disk lost.
      @cells[document] = [ document.pdf.attached? ? place(document.pdf.blob, DOCUMENTS, base, ".pdf") : MISSING ]
    end
  end

  # DATE_AMOUNT_NAME_ID-N.ext: N counts the record's files.
  def plan_attachments(record, attachments, folder, date, amount, name)
    @cells[record] = attachments.each_with_index.map do |attachment, index|
      blob = attachment.blob
      extension = File.extname(blob.filename.to_s).downcase
      place(blob, folder, [ date.iso8601, amount, clean(name), "#{record.id}-#{index + 1}" ], extension.match?(EXTENSION) ? extension : "")
    end
  end

  # Gives the file its path, and returns what its row's ファイル column says.
  def place(blob, folder, parts, extension)
    return MISSING unless blob.service.exist?(blob.key)

    path = unique("#{folder}/#{parts.compact_blank.join("_")}", extension)
    @stored << Stored.new(path:, blob:)
    path
  end

  # A stored file into the ZIP, a piece at a time. From the disk (where every
  # environment keeps its files) through one buffer that is used again and
  # again: reading a 3 MB photo as a new string each time leaves hundreds of MB
  # for the garbage collector over a year of them. Any other service streams
  # the blob in its own chunks.
  def copy(blob, zip)
    service = blob.service
    return blob.download { |chunk| zip.write(chunk) } unless service.respond_to?(:path_for)

    File.open(service.path_for(blob.key), "rb") do |file|
      buffer = +""
      zip.write(buffer) while file.read(COPY_CHUNK, buffer)
    end
  end

  # Windows and macOS usually take names that differ only in case or in how an
  # accent is composed for the same file, and unzipping would write one over
  # the other. So a name is taken once in any of those spellings.
  def unique(base, extension)
    candidate = "#{base}#{extension}"
    number = 1
    candidate = "#{base}-#{number += 1}#{extension}" until @taken.add?(candidate.unicode_normalize(:nfkc).downcase)
    candidate
  end

  # User text as part of a file name: nothing that could make a path or that a
  # file system refuses, no dots or spaces at its ends, and not too long.
  def clean(text)
    text.to_s.unicode_normalize(:nfc).gsub(/[[:space:]]+/, " ").gsub(UNSAFE, "").sub(/\A[. ]+/, "").first(NAME_LENGTH).sub(/[. ]+\z/, "")
  end

  def file_cell(record) = @cells[record]&.join("\n").presence

  # --- CSV

  # UTF-8 with a BOM and CRLF, which is what Excel opens without asking.
  def csv(rows)
    BOM + rows.map { |row| CSV.generate_line(row.map { |cell| cell_value(cell) }, row_sep: "\r\n") }.join
  end

  def cell_value(cell)
    case cell
    when Date then cell.iso8601
    when String then cell.match?(FORMULA) ? "'#{cell}" : cell
    else cell
    end
  end
end
