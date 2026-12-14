# frozen_string_literal: true

# 請求書・領収書. A draft is edited freely; 発行 locks it and stores its PDF;
# an issued 請求書 becomes a Revenue only through 売上として登録.
class DocumentsController < ApplicationController
  include ServesStoredFiles

  BLANK_ROWS = 3

  PREVIEW_HINTS = {
    profile: "事業者情報を登録すると、ここにプレビューが表示されます。",
    client: "取引先を選ぶと、ここにプレビューが表示されます。",
    issued_on: "発行日を入力すると、ここにプレビューが表示されます。",
    lines: "明細の数量と単価を入力すると、ここにプレビューが表示されます。",
    invalid: "入力内容を確かめてください。プレビューを表示できません。"
  }.freeze

  # The preview is requested while typing (debounced in the browser), by anyone in the demo.
  rate_limit to: 30, within: 1.minute, only: :preview, name: "preview", store: Freemon::RateLimit

  before_action :set_document, only: [ :show, :edit, :update, :destroy, :issue, :void, :register_revenue, :pdf ]
  before_action :require_draft, only: [ :edit, :update, :destroy ]

  def index
    render Views::Documents::Index.new(documents: documents.includes(:client, :lines, :revenue).newest_first,
      profile_saved: profile_saved?, any_clients: Current.book.clients.exists?)
  end

  def show
    render Views::Documents::Show.new(document: @document)
  end

  # A blank 請求書 or 領収書 (?kind=, and ?client_id= from the client list), a
  # 領収書 filled in from an issued 請求書 (?from_document=ID), or 複製: next
  # month's copy of any document (?copy_from=ID). Nothing is saved until the
  # form is submitted.
  def new
    copied = documents.find_by(id: params[:copy_from])
    invoice = documents.invoice.issued.find_by(id: params[:from_document])
    @document = if copied then Document.copy_of(copied)
    elsif invoice then Document.receipt_from(invoice)
    else documents.new(kind: requested_kind, issued_on: Date.current, client: Current.book.clients.find_by(id: params[:client_id]))
    end
    @document.due_on ||= @document.suggested_due_on # the client's 支払条件
    @document.number = documents.next_number(@document.kind, @document.issued_on.year)
    render_form Views::Documents::New, copied_from: copied
  end

  def create
    @document = documents.new(document_params)
    if @document.save
      redirect_to document_path(@document), notice: "下書きを保存しました。"
    else
      render_form Views::Documents::New, status: :unprocessable_entity
    end
  end

  def edit
    render_form Views::Documents::Edit
  end

  def update
    if @document.update(document_params.except(:kind, :source_document_id))
      redirect_to document_path(@document), notice: "下書きを保存しました。"
    else
      render_form Views::Documents::Edit, status: :unprocessable_entity
    end
  end

  def destroy
    @document.destroy
    redirect_to documents_path, notice: "下書きを削除しました。"
  end

  def issue
    return redirect_to(business_profile_path, alert: "発行する前に事業者情報を登録してください。") unless profile_saved?

    @document.issue!
    redirect_to document_path(@document), notice: "#{@document.kind_label}を発行しました。"
  rescue Document::NotIssuable
    redirect_to document_path(@document), alert: "すでに発行されています。"
  end

  def void
    @document.void!
    redirect_to document_path(@document), notice: "#{@document.kind_label}を無効にしました。"
  rescue Document::NotVoidable
    redirect_to document_path(@document), alert: @document.revenue ? "売上として登録されています。先にその売上を削除してください。" : "発行済みの書類だけ無効にできます。"
  end

  # 売上として登録. The year isn't created here: starting a year is the user's call.
  def register_revenue
    @document.register_revenue!
    redirect_to document_path(@document), notice: "売上として登録しました。"
  rescue Document::MissingFiscalYear => e
    redirect_to document_path(@document), alert: "#{e.year}年の年度がまだありません。年度を追加してから登録してください。"
  rescue Document::NotRegistrable
    redirect_to document_path(@document), alert: "この書類は売上として登録できません（発行済みの請求書で、未登録のものだけ登録できます）。"
  end

  # The form's live preview: the PDF this form would make, from the same
  # DocumentPdf as the issued file. The Document is built in memory and never
  # saved or validated, so nothing is written: no rows, no number taken, no
  # file. While the form can't make a document yet, a short hint (422, plain
  # text) says what's missing.
  def preview
    document = documents.new(preview_params)
    document.number = documents.next_number(document.kind, document.issued_on.year) if document.number.blank? && document.issued_on
    missing = preview_blocker(document)
    return render(plain: PREVIEW_HINTS.fetch(missing), status: :unprocessable_entity) if missing

    send_private_data DocumentPdf.new(document).render, filename: "preview.pdf", type: "application/pdf", disposition: "inline"
  rescue ArgumentError, ActiveRecord::RecordNotFound # an enum value or id the form doesn't offer
    render plain: PREVIEW_HINTS.fetch(:invalid), status: :unprocessable_entity
  end

  # The stored copy once issued. Drafts, and every document in the demo (which
  # stores no files), are rendered on request.
  def pdf
    data = @document.pdf.attached? ? @document.pdf.download : DocumentPdf.new(@document).render
    send_private_data data, filename: @document.pdf_filename, type: "application/pdf", disposition: "inline"
  end

  private

  # The current book's documents: another book's id is a 404.
  def documents = Current.book.documents

  def profile_saved? = Current.book.business_profile.present?

  def set_document
    @document = documents.find(params[:id])
  end

  def require_draft
    redirect_to document_path(@document), alert: "発行済みの書類は変更できません。" unless @document.draft?
  end

  def own_rate_limit? = action_name == "preview"

  def preview_blocker(document)
    if !profile_saved? then :profile
    elsif document.client&.book_id != Current.book.id then :client # none, or not one of this book's
    elsif document.issued_on.nil? then :issued_on
    elsif document.lines.empty? then :lines
    end
  end

  # The form as typed so far, as attributes for a new record: saved lines lose
  # their ids, and rows ticked 削除 or without a quantity and price yet are left out.
  def preview_params
    attributes = document_params
    rows = (attributes.delete(:lines_attributes) || {}).values.reject do |row|
      row[:_destroy] == "1" || !number?(row[:quantity]) || !number?(row[:unit_price])
    end
    attributes.merge(lines_attributes: rows.map { |row| row.except(:id, :_destroy) })
  end

  def number?(text) = text.to_s.match?(/\A-?\d+(\.\d+)?\z/)

  def requested_kind = Document.kinds.key?(params[:kind]) ? params[:kind] : "invoice"

  # Empty rows to type into; ones left blank aren't saved. Without JavaScript
  # there is always at least one more after saving.
  def render_form(view, copied_from: nil, **options)
    [ BLANK_ROWS - @document.lines.size, 1 ].max.times { @document.lines.build }
    @wide_layout = true # room for the preview beside the form
    render view.new(document: @document, clients: Current.book.clients.ordered, **{ copied_from: }.compact), **options
  end

  def document_params
    params.expect(document: [ :kind, :number, :issued_on, :transacted_on, :due_on, :client_id, :subject, :proviso, :notes,
                              :tax_inclusive, :withholding, :source_document_id,
                              lines_attributes: [ [ :id, :description, :quantity, :unit, :unit_price, :tax_rate, :_destroy ] ] ])
  end
end
