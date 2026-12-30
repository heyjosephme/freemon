# frozen_string_literal: true

require "csv"

# データのダウンロード: one ZIP of a fiscal year's records, to hand to someone
# who doesn't use the app (a tax accountant, say). Six CSV lists and the
# stored files, byte for byte:
#
#   経費.csv              one row per expense of the year (never one per file)
#   売上.csv              one row per sale of the year
#   請求書・領収書.csv     the book's documents issued in that calendar year, void ones too, no drafts
#   仕訳帳.csv            one row per journal line, in order, with the entry's 伝票番号 and 入力日
#                         (empty for an entry from before the history) and who was paid or billed
#   総勘定元帳.csv         account by account: 前期繰越 where there is one, then each line with its
#                         相手方勘定科目 and the running balance. An account's last 残高 is the
#                         貸借対照表's (both come from BalanceSheetReport)
#   訂正削除履歴.csv       what was corrected or deleted, one row per item that changed: the year's
#                         entries (also those moved out of the year, or deleted from it), and every
#                         change, from January 1st of the year until now, to an account the year
#                         uses. No baselines and no first versions: those are the books themselves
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
  LEDGER = "総勘定元帳"
  HISTORY = "訂正削除履歴"
  CSVS = [ EXPENSES, REVENUES, DOCUMENTS, JOURNAL, LEDGER, HISTORY ].map { |name| "#{name}.csv" }.freeze

  # In the ファイル column, for a file the record has but the disk doesn't.
  MISSING = "（ファイルが見つかりません）"
  TEMP_PREFIX = "freemon-export"

  EXPENSE_HEADERS = %w[ID 日付 支払先 内容 金額 カテゴリ 按分率 今年の経費計上額 支払元 インボイス 購入方法 区分 償却方法 耐用年数 ファイル].freeze
  REVENUE_HEADERS = %w[ID 日付 取引先 金額 源泉徴収 入金日 入金先 請求書番号 ファイル].freeze
  DOCUMENT_HEADERS = %w[種類 番号 発行日 取引日 取引先 金額 源泉徴収 状態 ファイル].freeze
  JOURNAL_HEADERS = %w[伝票番号 入力日 日付 摘要 支払先・取引先 借方科目 借方金額 貸方科目 貸方金額].freeze
  LEDGER_HEADERS = %w[勘定科目コード 勘定科目 伝票番号 入力日 日付 摘要 相手方勘定科目 借方金額 貸方金額 残高].freeze
  HISTORY_HEADERS = %w[対象 伝票番号 勘定科目コード 記録日時 区分 理由 入力者 項目 変更前 変更後].freeze
  # 対象: what a row of the history is about.
  ENTRY = "仕訳"
  ACCOUNT = "勘定科目"
  BROUGHT_FORWARD = "前期繰越"
  SUNDRIES = "諸口"
  STAMP = "%Y-%m-%d %H:%M:%S"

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
  Summary = Data.define(:expenses, :revenues, :documents, :journal_entries, :ledger_accounts, :history_rows,
                        :expense_files, :revenue_files, :document_files,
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
      ledger_accounts: ledger_pages.size, history_rows: I18n.with_locale(:ja) { history_rows.size },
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
      JOURNAL => [ JOURNAL_HEADERS, *journal_entries.flat_map { |entry| journal_rows(entry) } ],
      LEDGER => [ LEDGER_HEADERS, *ledger_pages.flat_map { |account, entries, brought_forward| ledger_rows(account, entries, brought_forward) } ],
      HISTORY => [ HISTORY_HEADERS, *history_rows ] }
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
      [ entry.number, entry.entered_on, entry.date, entry.description, counterparty(entry),
        *(line.debit? ? [ line.account.name, line.amount, nil, nil ] : [ nil, nil, line.account.name, line.amount ]) ]
    end
  end

  # 支払先 of the expense, or 取引先 of the sale, an entry was made from. Neither is in the 摘要 of every entry.
  def counterparty(entry)
    case entry.source_type
    when "Expense" then payees[entry.source_id]
    when "Revenue" then clients[entry.source_id]
    end
  end

  def payees = @payees ||= JournalFilter.payees(@book, journal_entries)

  def clients
    @clients ||= begin
      ids = journal_entries.filter_map { |entry| entry.source_id if entry.source_type == "Revenue" }.uniq
      ids.empty? ? {} : @book.revenues.where(id: ids).pluck(:id, :client_name).to_h
    end
  end

  # --- 総勘定元帳

  def report = @report ||= BalanceSheetReport.new(@fiscal_year)

  # [account, its entries of the year, 前期繰越] for every account that has an entry or a balance
  # brought forward, in the order of their codes: the pages of the 総勘定元帳.
  def ledger_pages
    @ledger_pages ||= begin
      by_account = journal_entries.each_with_object(Hash.new { |hash, id| hash[id] = [] }) do |entry, found|
        entry.lines.map(&:account_id).uniq.each { |id| found[id] << entry }
      end
      @book.accounts.ordered.filter_map do |account|
        brought_forward = report.opening_balance(account)
        [ account, by_account[account.id], brought_forward ] if by_account.key?(account.id) || brought_forward != 0
      end
    end
  end

  def ledger_rows(account, entries, brought_forward)
    balance = brought_forward
    opening = brought_forward.zero? ? [] : [ [ account.code, account.name, nil, nil, Date.new(@fiscal_year.year, 1, 1), BROUGHT_FORWARD, nil, nil, nil, balance ] ]
    opening + entries.flat_map do |entry|
      entry.lines.select { |line| line.account_id == account.id }.map do |line|
        balance += (line.debit? == account.debit_normal? ? line.amount : -line.amount)
        others = entry.counter_accounts(line)
        [ account.code, account.name, entry.number, entry.entered_on, entry.date, entry.description,
          (others.one? ? others.first.name : (SUNDRIES if others.any?)), (line.amount if line.debit?), (line.amount if line.credit?), balance ]
      end
    end
  end

  # --- 訂正削除履歴

  # One row per item a correction or a deletion changed, in the order they were recorded.
  def history_rows
    @history_rows ||= (entry_changes + account_changes).sort_by { |change| [ change.version.recorded_at, change.version.id ] }
                                                       .flat_map { |change| change_rows(change) }
  end

  # Corrections and deletions of the entries that were in this year before or after the change: an
  # entry moved to another year, or deleted with its expense or its year, is still told here.
  def entry_changes
    versions = @book.ledger_versions.of_entries
    numbers = versions.in_year(@fiscal_year.year).distinct.pluck(:record_number)
    changes_among(versions.where(record_number: numbers)) do |version, previous|
      [ version, previous ].any? { |either| either.content["year"] == @fiscal_year.year }
    end
  end

  # Every change, from January 1st of the year until now, to an account the year's books use: one
  # renamed the following February changes how this year reads when it is exported in March.
  def account_changes
    since = Time.zone.local(@fiscal_year.year, 1, 1)
    changes_among(@book.ledger_versions.of_accounts.where(record_number: ledger_pages.map { |account, *| account.id })) do |version, _previous|
      version.recorded_at >= since
    end
  end

  # LedgerChange for each correction or deletion among the versions that the block keeps, with the version before it.
  def changes_among(versions)
    versions.order(:record_number, :version).group_by(&:record_number).flat_map do |_number, of_the_record|
      of_the_record.each_cons(2).filter_map do |previous, version|
        LedgerChange.new(version, previous) if version.event.in?(%w[corrected deleted]) && yield(version, previous)
      end
    end
  end

  def change_rows(change)
    version = change.version
    account = version.record_type == LedgerHistory::ACCOUNT
    heading = [ account ? ACCOUNT : ENTRY, (version.record_number unless account), (change.previous.content["code"] if account),
                version.recorded_at.in_time_zone.strftime(STAMP), I18n.t("components.ledger_versions.events.#{version.event}"),
                I18n.t("components.ledger_cause.#{LedgerCauseWording.key(version)}"), who(version) ]
    # A deletion has nothing after it: each item is told as it last was.
    before_and_after = ->(before, after) { version.deleted? ? [ after, nil ] : [ before, after ] }
    fields = change.fields.map do |field|
      heading + [ I18n.t("components.ledger_versions.fields.#{field.name}"), *before_and_after.(shown(field, field.before), shown(field, field.after)) ]
    end
    fields + change.lines.map do |line|
      side = Freemon::Glossary.term(line.side == "debit" ? :debit : :credit)
      heading + [ "#{side} #{line.code} #{line.name}", *before_and_after.(line.before, line.after) ]
    end
  end

  # The person by the name they chose, or 利用者; nobody when nobody was signed in. Never an address.
  def who(version)
    return if version.user_id.nil?

    (@book.user.display_name.presence if version.user_id == @book.user_id) || I18n.t("components.ledger_versions.someone")
  end

  def shown(field, value)
    field.name == "account_type" && value ? Account.account_type_label(value) : value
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
