# frozen_string_literal: true

# 請求書・領収書. A draft is edited freely; 発行 locks it and stores its PDF;
# an issued 請求書 becomes a Revenue only through 売上として登録.
class DocumentsController < ApplicationController
  BLANK_ROWS = 3

  before_action :set_document, only: [ :show, :edit, :update, :destroy, :issue, :void, :register_revenue, :pdf ]
  before_action :require_draft, only: [ :edit, :update, :destroy ]

  def index
    render Views::Documents::Index.new(documents: Document.includes(:client, :lines, :revenue).newest_first)
  end

  def show
    render Views::Documents::Show.new(document: @document)
  end

  # A blank 請求書 or 領収書 (?kind=, and ?client_id= from the client list), a
  # 領収書 filled in from an issued 請求書 (?from_document=ID), or 複製: next
  # month's copy of any document (?copy_from=ID). Nothing is saved until the
  # form is submitted.
  def new
    copied = Document.find_by(id: params[:copy_from])
    invoice = Document.invoice.issued.find_by(id: params[:from_document])
    @document = if copied then Document.copy_of(copied)
    elsif invoice then Document.receipt_from(invoice)
    else Document.new(kind: requested_kind, issued_on: Date.current, client: Client.find_by(id: params[:client_id]))
    end
    @document.due_on ||= @document.suggested_due_on # the client's 支払条件
    @document.number = Document.next_number(@document.kind, @document.issued_on.year)
    render_form Views::Documents::New, copied_from: copied
  end

  def create
    @document = Document.new(document_params)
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
    return redirect_to(edit_business_profile_path, alert: "発行する前に事業者情報を登録してください。") unless BusinessProfile.exists?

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

  # The stored copy once issued. Drafts, and every document in the demo (which
  # stores no files), are rendered on request.
  def pdf
    data = @document.pdf.attached? ? @document.pdf.download : DocumentPdf.new(@document).render
    send_data data, filename: @document.pdf_filename, type: "application/pdf", disposition: "inline"
  end

  private

  def set_document
    @document = Document.find(params[:id])
  end

  def require_draft
    redirect_to document_path(@document), alert: "発行済みの書類は変更できません。" unless @document.draft?
  end

  def requested_kind = Document.kinds.key?(params[:kind]) ? params[:kind] : "invoice"

  # Empty rows to type into; ones left blank aren't saved. Without JavaScript
  # there is always at least one more after saving.
  def render_form(view, copied_from: nil, **options)
    [ BLANK_ROWS - @document.lines.size, 1 ].max.times { @document.lines.build }
    render view.new(document: @document, clients: Client.ordered, **{ copied_from: }.compact), **options
  end

  def document_params
    params.expect(document: [ :kind, :number, :issued_on, :transacted_on, :due_on, :client_id, :subject, :proviso, :notes,
                              :tax_inclusive, :withholding, :source_document_id,
                              lines_attributes: [ [ :id, :description, :quantity, :unit, :unit_price, :tax_rate, :_destroy ] ] ])
  end
end
