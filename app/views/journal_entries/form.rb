# frozen_string_literal: true

class Views::JournalEntries::Form < Views::Base
  def initialize(fiscal_year:, journal_entry:, list_params: {})
    @fiscal_year = fiscal_year
    @journal_entry = journal_entry
    @list_params = list_params
    @accounts = fiscal_year.book.accounts.ordered
  end

  def view_template
    url = @journal_entry.persisted? ? fiscal_year_journal_entry_path(@fiscal_year, @journal_entry) : fiscal_year_journal_entries_path(@fiscal_year)

    form_with(model: @journal_entry, url: url, class: "space-y-6", data: { controller: "journal-entry-form", **balance_texts }) do |f|
      # The 仕訳帳's search, so saving goes back to the list as it was.
      @list_params.each { |name, value| input(type: "hidden", name: name.to_s, value: value) }
      render Card.new do
        div(class: "mb-4") do
          f.label :date, t("common.date"), class: LABEL
          f.date_field :date, class: input_classes
          errors_for(f, :date)
        end

        div(class: "mb-4") do
          f.label :description, t(".description"), class: LABEL
          f.text_field :description, class: input_classes, placeholder: t(".description_placeholder")
          errors_for(f, :description)
        end

        @journal_entry.errors[:base].each do |error|
          p(class: "text-sm text-negative mb-2") { error }
        end
      end

      render Card.new(title: t(".lines")) do
        div(data: { "journal-entry-form-target": "lines" }) do
          f.fields_for :lines do |lf|
            render_line_fields(lf)
          end
        end

        div(class: "mt-4") do
          button(type: "button", class: "text-sm #{LINK}",
            data: { action: "journal-entry-form#addLine" }) { t(".add_line") }
        end

        # Balance indicator
        div(class: "mt-4 pt-4 border-t text-sm",
          data: { "journal-entry-form-target": "balance" }) do
          plain t(".balance.hint")
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@journal_entry.persisted? ? t("common.update") : t("common.register"),
            class: Button.classes)
          a(href: fiscal_year_journal_entries_path(@fiscal_year, @list_params),
            class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end

    # Template for adding new lines via Stimulus
    template(data: { "journal-entry-form-target": "template" }) do
      render_line_template
    end
  end

  private

  def render_line_fields(lf)
    div(class: "flex gap-3 items-end mb-3 line-fields") do
      div(class: "flex-1") do
        lf.label :account_id, term(:account_title), class: "block text-xs text-muted mb-1"
        lf.select :account_id, account_options, { include_blank: t("common.choose") }, class: input_classes_sm
      end

      div(class: "w-28") do
        lf.label :side, t(".side"), class: "block text-xs text-muted mb-1"
        lf.select :side, [ [ term(:debit), "debit" ], [ term(:credit), "credit" ] ], {}, class: input_classes_sm
      end

      div(class: "w-32") do
        lf.label :amount, t("common.amount"), class: "block text-xs text-muted mb-1"
        lf.number_field :amount, min: 1, class: input_classes_sm, placeholder: "¥",
          data: { action: "input->journal-entry-form#updateBalance" }
      end

      div(class: "pb-1") do
        lf.check_box :_destroy, class: "hidden"
        button(type: "button", class: "text-muted hover:text-negative cursor-pointer text-sm",
          data: { action: "journal-entry-form#removeLine" }) { "✕" }
      end
    end
  end

  def render_line_template
    # Plain HTML template for new lines (Stimulus will clone and inject this)
    div(class: "flex gap-3 items-end mb-3 line-fields") do
      div(class: "flex-1") do
        label(class: "block text-xs text-muted mb-1") { term(:account_title) }
        select(name: "journal_entry[lines_attributes][NEW_IDX][account_id]", class: input_classes_sm) do
          option(value: "") { t("common.choose") }
          account_options.each do |label_text, val|
            option(value: val) { label_text }
          end
        end
      end

      div(class: "w-28") do
        label(class: "block text-xs text-muted mb-1") { t(".side") }
        select(name: "journal_entry[lines_attributes][NEW_IDX][side]", class: input_classes_sm) do
          option(value: "debit") { term(:debit) }
          option(value: "credit") { term(:credit) }
        end
      end

      div(class: "w-32") do
        label(class: "block text-xs text-muted mb-1") { t("common.amount") }
        input(type: "number", name: "journal_entry[lines_attributes][NEW_IDX][amount]", min: 1, class: input_classes_sm, placeholder: "¥",
          data: { action: "input->journal-entry-form#updateBalance" })
      end

      div(class: "pb-1") do
        button(type: "button", class: "text-muted hover:text-negative cursor-pointer text-sm",
          data: { action: "journal-entry-form#removeLine" }) { "✕" }
      end
    end
  end

  # What the balance line says, for the Stimulus controller: it has no text of
  # its own, and puts the totals where %{debits} and %{credits} are.
  def balance_texts
    {
      journal_entry_form_hint_value: t(".balance.hint"),
      journal_entry_form_balanced_value: t(".balance.balanced", debits: "%{debits}", credits: "%{credits}"),
      journal_entry_form_unbalanced_value: t(".balance.unbalanced", debits: "%{debits}", credits: "%{credits}")
    }
  end

  def account_options
    @accounts.map { |a| [ a.display_name, a.id ] }
  end

  def errors_for(f, field)
    @journal_entry.errors[field].each do |error|
      p(class: "mt-1 text-sm text-negative") { error }
    end
  end

  def input_classes
    "block w-full #{INPUT}"
  end

  def input_classes_sm
    "block w-full rounded-md border-0 bg-surface py-1 px-2 text-sm text-ink ring-1 ring-inset ring-line-strong outline-none focus:ring-2 focus:ring-primary"
  end
end
