# frozen_string_literal: true

require "prawn"
require "prawn/table"

# The A4 PDF of a 請求書 or 領収書, in the usual Japanese arrangement: title,
# recipient on the left and issuer on the right, the amount, the line items,
# the tax for each rate, 振込先 and 備考.
#
# It carries what a 適格請求書 needs: the issuer's name and 登録番号, the
# transaction date, each line with reduced-rate items marked ※, the total and
# 消費税 for each rate, and the recipient's name. Without a 登録番号 it is an
# ordinary 請求書 and simply leaves the number out.
#
# It is always Japanese, whatever language its author reads the interface
# in: it goes to Japanese clients and the tax office. Its text is written
# here, not in config/locales, and it is drawn with the locale set to Japanese
# so that nothing it formats follows the reader's.
#
# The font is BIZ UDPGothic (SIL Open Font License, vendor/fonts). It is
# TrueType, so Prawn embeds only the glyphs a document uses.
class DocumentPdf
  FONT = Rails.root.join("vendor/fonts/BIZUDPGothic-Regular.ttf").to_s
  INK = "1F2A2E"
  MUTED = "5F6B70"
  LINE = "C9D0D2"
  SUNKEN = "EEF1F1"
  WATERMARKS = { "draft" => "下書き", "void" => "無効" }.freeze
  LINE_COLUMNS = [ 204, 45, 40, 75, 45, 90 ].freeze # 品目, 数量, 単位, 単価, 税率, 金額

  def initialize(document, profile: document.book.profile)
    @document = document
    @profile = profile
    @totals = document.totals
    @recipient = document.recipient
  end

  def render = I18n.with_locale(:ja) { draw }

  private

  def draw
    @pdf = Prawn::Document.new(page_size: "A4", margin: 48, info: { Title: "#{@document.printed_kind} #{@document.number}", Creator: "Freemon" })
    @pdf.font_families.update("jp" => { normal: FONT })
    @pdf.font "jp", size: 9.5
    @pdf.fill_color INK
    @pdf.stroke_color LINE
    @pdf.default_leading 3

    title
    parties
    subject
    headline
    line_items
    summary
    bank_details if @document.invoice? && @profile.bank_details?
    notes if @document.notes.present?
    watermark
    @pdf.render
  end

  attr_reader :pdf

  def width = pdf.bounds.width

  def title
    heavy { pdf.text @document.printed_kind.chars.join("　"), size: 22, align: :center }
    pdf.move_down 14
    meta = [ "No. #{@document.number}", "発行日 #{date(@document.issued_on)}" ]
    meta << "取引日 #{date(@document.transacted_on)}" if @document.transacted_on && @document.transacted_on != @document.issued_on
    pdf.text meta.join("\n"), align: :right, size: 9
    pdf.move_down 10
  end

  # Recipient top-left, issuer top-right, both starting on the same line.
  def parties
    top = pdf.cursor
    bottoms = []

    pdf.bounding_box([ 0, top ], width: 270) do
      pdf.text "〒#{@recipient.postal_code}", size: 9 if @recipient.postal_code.present?
      pdf.text @recipient.address, size: 9 if @recipient.address.present?
      pdf.move_down 6
      pdf.text "#{@recipient.name} #{@recipient.honorific}", size: 14
      pdf.move_down 4
      pdf.stroke { pdf.stroke_color INK; pdf.line_width 0.8; pdf.horizontal_line 0, 270 }
      bottoms << pdf.y
    end

    pdf.bounding_box([ width - 200, top ], width: 200) do
      @profile.names.each_with_index { |name, index| pdf.text name, size: index.zero? ? 11 : 9.5 }
      pdf.move_down 4
      pdf.text "〒#{@profile.postal_code}", size: 9 if @profile.postal_code.present?
      pdf.text @profile.address, size: 9 if @profile.address.present?
      pdf.text "TEL #{@profile.phone}", size: 9 if @profile.phone.present?
      pdf.text @profile.email, size: 9 if @profile.email.present?
      if @profile.registration_number.present?
        pdf.move_down 4
        pdf.text "登録番号 #{@profile.registration_number}", size: 9
      end
      bottoms << pdf.y
    end

    pdf.y = bottoms.min - 22
  end

  def subject
    pdf.text "件名　#{@document.subject}", size: 11 if @document.subject.present?
    pdf.move_down 6
    pdf.text @document.invoice? ? "下記の通りご請求申し上げます。" : "下記の通り領収いたしました。", size: 9, color: MUTED
    pdf.move_down 12
  end

  # 請求金額 / 領収金額: what the client pays, after any 源泉徴収.
  def headline
    top = pdf.cursor
    pdf.bounding_box([ 0, top ], width: 290) do
      pdf.text @document.invoice? ? "ご請求金額" : "領収金額", size: 10, color: MUTED
      pdf.move_down 4
      heavy do
        pdf.formatted_text [ { text: yen(@totals.amount_due), size: 22 }, { text: "　#{amount_note}", size: 10 } ]
      end
      pdf.move_down 5
      pdf.stroke { pdf.stroke_color INK; pdf.line_width 1.5; pdf.horizontal_line 0, 290 }
    end
    bottom = pdf.y

    aside = []
    aside << "お支払期限　#{date(@document.due_on)}" if @document.invoice? && @document.due_on
    aside << "但し　#{@document.proviso}" if @document.receipt? && @document.proviso.present?
    pdf.bounding_box([ 310, top - 14 ], width: width - 310) { pdf.text aside.join("\n"), size: 9.5, leading: 5 } if aside.any?

    pdf.y = bottom - 22
  end

  # The headline is tax-inclusive, and after 源泉徴収 when there is any.
  def amount_note = @totals.withholding_tax.positive? ? "(税込・源泉徴収後)" : "(税込)"

  def line_items
    price_label = @document.tax_inclusive ? "単価 (税込)" : "単価 (税抜)"
    rows = [ [ "品目", "数量", "単位", price_label, "税率", "金額" ] ]
    @document.current_lines.each do |line|
      rows << [ line.reduced? ? "#{line.description} ※" : line.description, quantity(line.quantity), line.unit.to_s, yen(line.unit_price),
                line.exempt? ? "対象外" : "#{DocumentLine::RATES[line.tax_rate]}%", yen(line.amount) ]
    end

    pdf.table(rows, header: true, column_widths: LINE_COLUMNS, cell_style: cell_style) do |table|
      table.row(0).background_color = SUNKEN
      table.row(0).text_color = MUTED
      table.row(0).size = 8.5
      table.columns([ 1, 3, 4, 5 ]).align = :right
    end
    if @document.current_lines.any?(&:reduced?)
      pdf.move_down 5
      pdf.text "※ は軽減税率 (8%) 対象", size: 8.5, color: MUTED
    end
    pdf.move_down 16
  end

  # Left: the amount and 消費税 for each tax rate. Right: the totals.
  def summary
    rates = [ [ "税率区分", "対象額 (税抜)", "消費税" ] ]
    @totals.groups.each do |group|
      label = { "standard" => "10% 対象", "reduced" => "8% 対象 ※", "exempt" => "対象外" }.fetch(group.tax_rate)
      rates << [ label, yen(group.net), group.percent ? yen(group.tax) : "—" ]
    end

    sums = [ [ "小計 (税抜)", yen(@totals.subtotal) ], [ "消費税", yen(@totals.tax) ], [ "合計 (税込)", yen(@totals.total) ] ]
    sums << [ "源泉徴収税額", yen(-@totals.withholding_tax) ] if @totals.withholding_tax.positive?
    sums << [ @document.invoice? ? "ご請求金額" : "領収金額", yen(@totals.amount_due) ]

    pdf.start_new_page if pdf.cursor < 26 * [ rates.size, sums.size ].max
    top = pdf.cursor
    bottoms = []

    pdf.bounding_box([ 0, top ], width: 270) do
      pdf.table(rates, header: true, column_widths: [ 90, 100, 80 ], cell_style: cell_style.merge(size: 9)) do |table|
        table.row(0).background_color = SUNKEN
        table.row(0).text_color = MUTED
        table.row(0).size = 8.5
        table.columns(1..2).align = :right
      end
      bottoms << pdf.y
    end

    pdf.bounding_box([ width - 200, top ], width: 200) do
      pdf.table(sums, column_widths: [ 100, 100 ], cell_style: cell_style) do |table|
        table.column(1).align = :right
        table.row(-1).background_color = SUNKEN
        table.row(-1).size = 11
      end
      bottoms << pdf.y
    end

    pdf.y = bottoms.min - 24
  end

  def bank_details
    section "お振込先"
    account = [ @profile.bank_name, @profile.bank_branch, @profile.printed_bank_account_type, @profile.bank_account_number ].compact_blank.join("　")
    pdf.text account
    pdf.text "口座名義　#{@profile.bank_account_holder}" if @profile.bank_account_holder.present?
    pdf.move_down 18
  end

  def notes
    section "備考"
    pdf.text @document.notes
  end

  def section(heading)
    pdf.start_new_page if pdf.cursor < 70
    pdf.text heading, size: 8.5, color: MUTED
    pdf.move_down 3
    pdf.stroke { pdf.stroke_color LINE; pdf.line_width 0.5; pdf.horizontal_line 0, width }
    pdf.move_down 7
  end

  # Drafts and voided documents say so across every page.
  def watermark
    text = WATERMARKS[@document.status] or return

    pdf.repeat(:all) do
      pdf.transparent(0.1) do
        pdf.draw_text text, at: [ 90, 300 ], size: 110, rotate: 35
      end
    end
  end

  def cell_style
    { borders: [ :bottom ], border_color: LINE, border_width: 0.5, padding: [ 6, 6, 7, 6 ], size: 9.5 }
  end

  # The one bundled weight, thickened with a hairline stroke for the title and the amount.
  def heavy(&)
    pdf.stroke_color INK
    pdf.line_width 0.45
    pdf.text_rendering_mode(:fill_stroke, &)
  end

  def yen(amount)
    Freemon::Yen.format(amount)
  end

  def quantity(value) = ActiveSupport::NumberHelper.number_to_rounded(value, precision: 2, strip_insignificant_zeros: true, delimiter: ",")

  def date(value) = value.strftime("%Y年%-m月%-d日")
end
