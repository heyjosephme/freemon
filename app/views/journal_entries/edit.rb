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
  end
end
