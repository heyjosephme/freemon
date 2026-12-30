# frozen_string_literal: true

class JournalEntriesController < ApplicationController
  before_action :set_fiscal_year
  before_action :set_journal_entry, only: [ :edit, :update, :destroy ]

  def index
    @journal_entries = @fiscal_year.journal_entries.includes(lines: :account).chronological.to_a
    versions = Current.book.ledger_versions
    filter = JournalFilter.new(@journal_entries, params, payees: JournalFilter.payees(Current.book, @journal_entries))
    @books_print = true # a landscape sheet (the layout)
    render Views::JournalEntries::Index.new(
      fiscal_year: @fiscal_year, filter: filter, identity: print_identity,
      corrected: versions.corrected(@journal_entries.map(&:number)), deleted: versions.deletions.in_year(@fiscal_year.year).count
    )
  end

  def new
    @journal_entry = @fiscal_year.journal_entries.build(date: Date.new(@fiscal_year.year, 1, 1))
    2.times { @journal_entry.lines.build }
    render Views::JournalEntries::New.new(fiscal_year: @fiscal_year, journal_entry: @journal_entry)
  end

  def create
    @journal_entry = @fiscal_year.journal_entries.build(journal_entry_params)
    if @journal_entry.save
      redirect_to fiscal_year_journal_entries_path(@fiscal_year), notice: t("flash.journal_entries.created")
    else
      render Views::JournalEntries::New.new(fiscal_year: @fiscal_year, journal_entry: @journal_entry), status: :unprocessable_entity
    end
  end

  def edit
    unless @journal_entry.manual?
      redirect_to list_path, alert: t("flash.journal_entries.generated_edit_source")
      return
    end
    render Views::JournalEntries::Edit.new(fiscal_year: @fiscal_year, journal_entry: @journal_entry, list_params: list_params)
  end

  def update
    unless @journal_entry.manual?
      redirect_to list_path, alert: t("flash.journal_entries.generated_not_editable")
      return
    end

    if @journal_entry.update(journal_entry_params)
      redirect_to list_path, notice: t("flash.journal_entries.updated")
    else
      render Views::JournalEntries::Edit.new(fiscal_year: @fiscal_year, journal_entry: @journal_entry, list_params: list_params), status: :unprocessable_entity
    end
  end

  def destroy
    unless @journal_entry.manual?
      redirect_to list_path, alert: t("flash.journal_entries.generated_delete_source")
      return
    end

    @journal_entry.destroy
    redirect_to list_path, notice: t("flash.journal_entries.destroyed")
  end

  private

  def set_fiscal_year
    @fiscal_year = Current.book.fiscal_years.find(params[:fiscal_year_id])
  end

  def set_journal_entry
    @journal_entry = @fiscal_year.journal_entries.find(params[:id])
  end

  # The 仕訳帳 as it was searched when the form was opened: read through the
  # filter, so only what it understands goes into an address, and never an
  # address that was sent.
  def list_params = JournalFilter.new([], params).to_params

  def list_path = fiscal_year_journal_entries_path(@fiscal_year, list_params)

  def journal_entry_params
    params.expect(journal_entry: [ :date, :description, lines_attributes: [ [ :id, :account_id, :side, :amount, :_destroy ] ] ])
  end
end
