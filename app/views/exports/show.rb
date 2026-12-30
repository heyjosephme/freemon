# frozen_string_literal: true

# データのダウンロード: what the year's ZIP holds, and the button that builds it.
class Views::Exports::Show < Views::Base
  def initialize(fiscal_year:, summary:, files:)
    @fiscal_year = fiscal_year
    @summary = summary
    @files = files
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: fiscal_year_path(@fiscal_year))

    div(class: "max-w-2xl space-y-6") do
      render Card.new do
        p(class: "mb-4 text-sm text-ink") { t(".intro", year: @fiscal_year.year) }
        contents
        notes
        download
        # What the files are, and the papers that go with the books.
        p(class: "mt-6 text-sm text-muted", id: "export-manual") { a(href: manuals_path, class: LINK) { t(".manual") } }
      end
    end
  end

  private

  # The file names are what is in the ZIP: Japanese in every language (YearExport).
  def contents
    table(class: "min-w-full divide-y divide-line", id: "export-contents") do
      tbody(class: "divide-y divide-line") do
        row(YearExport::CSVS[0], t(".expenses"), @summary.expenses)
        row(YearExport::CSVS[1], t(".revenues"), @summary.revenues)
        row(YearExport::CSVS[2], t(".documents"), @summary.documents)
        row(YearExport::CSVS[3], t(".journal_entries"), @summary.journal_entries)
        row(YearExport::CSVS[4], t(".general_ledger"), @summary.ledger_accounts)
        row(YearExport::CSVS[5], t(".history"), @summary.history_rows)
        if @files
          row("#{YearExport::EXPENSES}/", t(".expense_files"), @summary.expense_files)
          row("#{YearExport::REVENUES}/", t(".revenue_files"), @summary.revenue_files)
          row("#{YearExport::DOCUMENTS}/", t(".document_files"), @summary.document_files)
        end
      end
    end
    p(class: "mt-3 text-sm text-muted", id: "export-no-files") { t(".no_files_in_demo") } unless @files
  end

  def row(name, what, count)
    tr do
      td(class: "py-2 pr-4 text-sm font-medium text-ink whitespace-nowrap") { name }
      td(class: "py-2 pr-4 text-sm text-muted") { what }
      td(class: "py-2 text-sm text-right tabular-nums text-ink") { count.to_s }
    end
  end

  # Things worth knowing before handing the ZIP over. None of them stops the download.
  def notes
    notes = []
    notes << proc { plain t(".without_payee", count: @summary.without_payee) } if @summary.without_payee.positive?
    if @summary.receipts_missing.positive?
      notes << proc do
        plain t(".receipts_missing", count: @summary.receipts_missing)
        whitespace
        a(href: fiscal_year_expenses_path(@fiscal_year, needs: "receipt"), class: LINK) { t(".check_expenses") }
      end
    end
    if @summary.carried_depreciation.positive?
      notes << proc { plain t(".carried_depreciation", amount: yen(@summary.carried_depreciation), expenses: YearExport::CSVS[0], journal: YearExport::CSVS[3]) }
    end
    return if notes.empty?

    ul(class: "mt-4 space-y-1 text-sm text-muted list-disc pl-5", id: "export-notes") do
      notes.each { |note| li(&note) }
    end
  end

  # A plain form post, outside Turbo: the answer is a file, not a page.
  def download
    div(class: "mt-6") do
      button_to t(".download"), fiscal_year_export_path(@fiscal_year), method: :post, class: Button.classes,
        form: { data: { turbo: false }, id: "export-download" }
    end
  end
end
