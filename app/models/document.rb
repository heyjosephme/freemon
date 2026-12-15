# frozen_string_literal: true

# A 請求書 or 領収書 with line items. It starts as a draft; issuing it stores
# the generated PDF and locks the content, and an issued document can only be
# voided. Nothing here touches the books: an issued 請求書 becomes a Revenue
# only when the user asks (#register_revenue!).
class Document < ApplicationRecord
  class NotIssuable < StandardError; end
  class NotVoidable < StandardError; end
  class NotRegistrable < StandardError; end

  # register_revenue! needs the fiscal year of the issue date to exist already.
  class MissingFiscalYear < StandardError
    attr_reader :year

    def initialize(year)
      @year = year
      super("#{year}年の年度がありません")
    end
  end

  # What a document is headed, which is always Japanese. The interface's own
  # names for kinds and statuses are in config/locales (enums.document.…).
  PRINTED_KINDS = { "invoice" => "請求書", "receipt" => "領収書" }.freeze
  NUMBER_PREFIXES = { "invoice" => "INV", "receipt" => "REC" }.freeze
  # What may still change once a document has been issued.
  UNLOCKED_ATTRIBUTES = %w[status revenue_id updated_at].freeze

  Recipient = Data.define(:name, :honorific, :postal_code, :address)
  # Who issues it, as it is printed. `bank` is the 振込先, or nil when none is printed.
  Issuer = Data.define(:trade_name, :name, :postal_code, :address, :phone, :email, :registration_number, :bank) do
    # 屋号 over 氏名, each on its own line when both are set.
    def names = [ trade_name, name ].compact_blank
  end
  Bank = Data.define(:bank_name, :branch, :account_type, :number, :holder) do
    def summary = [ bank_name, branch, account_type, number ].compact_blank.join("　")
  end

  # First, so it stops the delete before the lines go.
  before_destroy :ensure_draft, prepend: true

  belongs_to :book
  belongs_to :client, optional: true # validated below, for a Japanese message
  belongs_to :revenue, optional: true
  belongs_to :source_document, class_name: "Document", optional: true
  # The issuer's address and the 振込先 picked on the form. Neither: the book's default.
  belongs_to :business_address, optional: true
  belongs_to :bank_account, optional: true
  has_many :receipts, class_name: "Document", foreign_key: :source_document_id, inverse_of: :source_document, dependent: :nullify
  has_many :lines, -> { order(:position, :id) }, class_name: "DocumentLine", inverse_of: :document, dependent: :destroy
  has_one_attached :pdf

  accepts_nested_attributes_for :lines, allow_destroy: true,
    reject_if: ->(attributes) { attributes["description"].blank? && attributes["unit_price"].blank? }

  enum :kind, { invoice: 0, receipt: 1 }, default: :invoice
  enum :status, { draft: 0, issued: 1, void: 2 }, default: :draft

  before_validation :assign_number, :number_lines

  validates :client, presence: true
  validates :number, presence: true, uniqueness: { scope: [ :book_id, :kind ] }
  validates :issued_on, presence: true
  validate :has_lines_and_amount
  validate :references_in_the_same_book
  validate :content_unchanged, on: :update, if: :locked?

  scope :newest_first, -> { order(issued_on: :desc, id: :desc) }

  # The next free number for a kind and year: INV-2026-001, INV-2026-002, …
  # Numbers run per book: book.documents.next_number(kind, year).
  def self.next_number(kind, year)
    prefix = "#{NUMBER_PREFIXES.fetch(kind.to_s)}-#{year}-"
    last = where(kind:).where("number LIKE ?", "#{sanitize_sql_like(prefix)}%").pluck(:number)
                       .filter_map { |number| number.delete_prefix(prefix)[/\A\d+\z/]&.to_i }.max
    format("%s%03d", prefix, last.to_i + 1)
  end

  # A 領収書 for an issued 請求書: the same client, lines and tax settings.
  def self.receipt_from(invoice, issued_on: Date.current)
    new(book: invoice.book, kind: :receipt, client: invoice.client, subject: invoice.subject, issued_on:,
        proviso: invoice.subject.presence && "#{invoice.subject}として",
        tax_inclusive: invoice.tax_inclusive, withholding: invoice.withholding, source_document: invoice) do |receipt|
      invoice.lines.each { |line| receipt.lines.build(line.slice(*DocumentLine::COPIED)) }
    end
  end

  # 複製: next month's version of any document, as a new draft. The client,
  # lines, tax settings and notes are copied (not the issuer's address and
  # bank account: a copy starts on today's defaults); the dates move a month later and
  # so do the months written in 件名, 但し書き and the line descriptions
  # (MonthShift). A source without a 支払期限 gets one from the client's 支払条件.
  def self.copy_of(source)
    new(book: source.book, kind: source.kind, client: source.client, notes: source.notes,
        tax_inclusive: source.tax_inclusive, withholding: source.withholding,
        issued_on: MonthShift.date(source.issued_on),
        transacted_on: source.transacted_on && MonthShift.date(source.transacted_on),
        due_on: source.due_on && MonthShift.date(source.due_on),
        subject: MonthShift.text(source.subject), proviso: MonthShift.text(source.proviso)) do |copy|
      source.lines.each do |line|
        copy.lines.build(line.slice(*DocumentLine::COPIED).merge(description: MonthShift.text(line.description)))
      end
      copy.due_on ||= copy.suggested_due_on
    end
  end

  def printed_kind = PRINTED_KINDS[kind]
  def kind_label = self.class.enum_label(:kind, kind)
  def status_label = self.class.enum_label(:status, status)

  # Issued or void in the database: the content can no longer change.
  def locked? = persisted? && status_in_database != "draft"

  def current_lines = lines.reject(&:marked_for_destruction?)

  def totals = DocumentTotals.new(current_lines, tax_inclusive:, withholding:)

  # Who it's addressed to: as issued, or the client as they are now for a draft.
  def recipient
    if recipient_name.present?
      Recipient.new(name: recipient_name, honorific: recipient_honorific, postal_code: recipient_postal_code, address: recipient_address)
    else
      Recipient.new(name: client&.name, honorific: client&.printed_honorific, postal_code: client&.postal_code, address: client&.address)
    end
  end

  # Who issues it: as issued, or for a draft the book's settings as they are
  # now, with the address and bank account picked on the form (the book's
  # defaults when none is picked, or the one picked has been deleted).
  def issuer = issuer_recorded? ? issuer_as_issued : current_issuer

  # The address and bank account a draft prints. Never another book's,
  # whatever id it was given.
  def chosen_address = own(business_address) || book.business_addresses.default
  def chosen_bank_account = own(bank_account) || book.bank_accounts.default

  # 支払期限 from the client's 支払条件 and the issue date, for a 請求書.
  def suggested_due_on = (client&.due_date_for(issued_on) if invoice? && issued_on)

  # 取引年月日 on the PDF; the issue date unless one was entered.
  def transaction_date = transacted_on || issued_on

  def pdf_filename = "#{number}.pdf"

  # Locks the content, with the recipient and the issuer as they are now
  # written onto it, and stores the PDF as the issuer's copy. The public demo
  # stores no files, so there the PDF is rendered again on each request.
  def issue!
    raise NotIssuable, "下書きではありません" unless draft?
    raise NotIssuable, "事業者情報が未登録です" unless book.reload_business_profile # as saved now, not as first loaded

    transaction do
      update!(status: :issued, recipient_name: client.name, recipient_honorific: client.printed_honorific,
              recipient_postal_code: client.postal_code, recipient_address: client.address, **issuer_record(current_issuer))
      unless Freemon::Demo.enabled?
        pdf.attach(io: StringIO.new(DocumentPdf.new(self).render), filename: pdf_filename, content_type: "application/pdf")
      end
    end
  end

  # Not while it's registered as a sale: delete the Revenue first, so voiding
  # never leaves one behind.
  def void!
    raise NotVoidable, "発行済みではありません" unless issued?
    raise NotVoidable, "売上として登録されています" if revenue

    update!(status: :void)
  end

  def revenue_registrable? = invoice? && issued? && revenue.nil?

  # 売上として登録: a Revenue for the tax-inclusive total (before 源泉徴収) on
  # the issue date, carrying the 源泉徴収税額, with a copy of the PDF, so removing the file from the
  # Revenue leaves the issued copy alone. It starts unreceived (売掛金), to come
  # into the 振込先 the 請求書 asked to be paid into.
  def register_revenue!
    raise NotRegistrable, "売上として登録できません" unless revenue_registrable?

    fiscal_year = book.fiscal_years.find_by(year: issued_on.year) or raise MissingFiscalYear, issued_on.year

    transaction do
      sale = fiscal_year.revenues.create!(client_name: recipient.name, amount: totals.total,
                                          withholding_tax: totals.withholding_tax, date: issued_on,
                                          deposit_account: (chosen_bank_account&.account if invoice?))
      if pdf.attached?
        sale.invoices.attach(io: StringIO.new(pdf.download), filename: pdf_filename, content_type: "application/pdf")
      end
      update!(revenue: sale)
      sale
    end
  end

  private

  def assign_number
    self.number = book.documents.next_number(kind, issued_on.year) if number.blank? && issued_on && book
  end

  def issuer_recorded? = issuer_trade_name.present? || issuer_name.present?

  def issuer_as_issued
    bank = if issuer_bank_name.present?
      Bank.new(bank_name: issuer_bank_name, branch: issuer_bank_branch, account_type: issuer_bank_account_type,
               number: issuer_bank_account_number, holder: issuer_bank_account_holder)
    end
    Issuer.new(trade_name: issuer_trade_name, name: issuer_name, postal_code: issuer_postal_code, address: issuer_address,
               phone: issuer_phone, email: issuer_email, registration_number: issuer_registration_number, bank:)
  end

  # A 領収書 prints no 振込先, and neither does a 請求書 whose bank account
  # lacks a bank name or a number.
  def current_issuer
    profile = book.profile
    address = chosen_address
    account = (chosen_bank_account if invoice?)
    bank = if account&.complete?
      Bank.new(bank_name: account.bank_name, branch: account.branch, account_type: account.printed_account_type,
               number: account.number, holder: account.holder)
    end
    Issuer.new(trade_name: profile.trade_name, name: profile.name, postal_code: address&.postal_code, address: address&.address,
               phone: profile.phone, email: profile.email, registration_number: profile.registration_number, bank:)
  end

  def issuer_record(issuer)
    bank = issuer.bank
    { issuer_trade_name: issuer.trade_name, issuer_name: issuer.name, issuer_postal_code: issuer.postal_code,
      issuer_address: issuer.address, issuer_phone: issuer.phone, issuer_email: issuer.email,
      issuer_registration_number: issuer.registration_number, issuer_bank_name: bank&.bank_name, issuer_bank_branch: bank&.branch,
      issuer_bank_account_type: bank&.account_type, issuer_bank_account_number: bank&.number, issuer_bank_account_holder: bank&.holder }
  end

  def own(record) = (record if record && record.book_id == book_id)

  # A document's client, the 請求書 a 領収書 came from, the sale it was
  # registered as, and the address and bank account it prints are all in its
  # own book, whatever ids a form sends.
  def references_in_the_same_book
    errors.add(:client, :other_book) if client && client.book_id != book_id
    errors.add(:source_document, :other_book) if source_document && source_document.book_id != book_id
    errors.add(:revenue, :other_book) if revenue && revenue.book&.id != book_id
    errors.add(:business_address, :other_book) if business_address && business_address.book_id != book_id
    errors.add(:bank_account, :other_book) if bank_account && bank_account.book_id != book_id
  end

  # Only while it stays a draft: issuing must not touch the lines.
  def number_lines
    return unless draft?

    current_lines.each_with_index { |line, index| line.position = index }
  end

  def has_lines_and_amount
    if current_lines.empty?
      errors.add(:base, :no_lines)
    elsif !totals.total.positive?
      errors.add(:base, :no_total)
    end
  end

  def content_unchanged
    errors.add(:base, :locked) if (changed - UNLOCKED_ATTRIBUTES).any?
  end

  def ensure_draft
    return if draft?

    errors.add(:base, :locked_against_deletion)
    throw :abort
  end
end
