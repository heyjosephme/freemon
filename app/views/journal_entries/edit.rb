# frozen_string_literal: true

class Views::JournalEntries::Edit < Views::Base
  def initialize(fiscal_year:, journal_entry:, list_params: {})
    @fiscal_year = fiscal_year
    @journal_entry = journal_entry
    @list_params = list_params # the 仕訳帳's search, to go back to it as it was
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: fiscal_year_journal_entries_path(@fiscal_year, @list_params))
    render Views::JournalEntries::Form.new(fiscal_year: @fiscal_year, journal_entry: @journal_entry, list_params: @list_params)

    # Outside the form above (a form can't hold another). The entry leaves the 仕訳帳; its last
    # content stays in the history, under 削除された仕訳.
    div(class: "mt-6", id: "delete-entry") do
      button_to t("common.delete"), fiscal_year_journal_entry_path(@fiscal_year, @journal_entry),
        method: :delete,
        params: @list_params, # back to the 仕訳帳 as it was searched
        class: "text-negative hover:underline underline-offset-4 text-sm cursor-pointer",
        data: { turbo_confirm: t(".confirm_delete", description: @journal_entry.description_was || @journal_entry.description) }
    end
  end
end
