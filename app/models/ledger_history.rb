# frozen_string_literal: true

# The history of the books (docs/yuryo_denshi_choubo.md, 優良な電子帳簿): every
# creation, correction and deletion of a journal entry leaves a version in
# `ledger_versions`, with the whole entry as it then was. Users edit and save
# as before; this is what stays behind.
#
# JournalEntry calls it from its own callbacks, so whatever saves or destroys
# an entry records it, inside the same transaction: the change and its version
# are saved together or not at all. Nothing is written when the entry is what
# its latest version already says.
#
#   - The content is read back from the database, lines in the order of their
#     ids, not taken from the objects in memory.
#   - Two contents are the same when year, date, 摘要 and each line's account
#     (by id), side and amount are. The account's code and name are kept in
#     the version as they were that day, and are not compared: renaming an
#     account corrects no entry.
#   - A deleted entry's version holds the content of the one before it.
#   - An entry that is about to change and has no version at all is refused
#     (MissingHistory): what it was would be lost.
#   - A new entry whose number already has a history is refused (NumberTaken):
#     two entries would be told as one.
#
# Who and why: `actor` is the signed-in user, named by ApplicationController
# for the length of a request and empty everywhere else (a task, a job, a
# migration). `caused_by` names the record whose save or deletion set things
# off: an expense, a sale, a year, the book for 期首残高; a manual entry has
# none. Both live in a CurrentAttributes of their own, which Rails clears
# around every request and every job.
module LedgerHistory
  JOURNAL_ENTRY = "journal_entry"
  # An account of the book, by its id: its code, name and type. Every entry
  # that uses it reads differently when one of them changes, in every year,
  # and no entry's own history shows it. (Its English name is how it is shown
  # to someone reading English, and no part of the books.)
  ACCOUNT = "account"
  ACCOUNT_TYPES = { 0 => "asset", 1 => "liability", 2 => "equity", 3 => "revenue", 4 => "expense" }.freeze
  COMPARED = %w[year date description].freeze
  COMPARED_IN_A_LINE = %w[account_id side amount].freeze
  SIDES = { 0 => "debit", 1 => "credit" }.freeze

  class MissingHistory < StandardError; end
  class NumberTaken < StandardError; end

  class Context < ActiveSupport::CurrentAttributes
    attribute :actor, :cause
  end

  class << self
    def actor = Context.actor

    def actor=(user)
      Context.actor = user
    end

    # Everything recorded inside the block is put down to this record. The outermost one counts:
    # deleting a year deletes its expenses, and their entries went because the year did.
    def caused_by(record, event)
      return yield if Context.cause

      begin
        Context.cause = [ record, event ]
        yield
      ensure
        Context.cause = nil
      end
    end

    # After an entry was created or saved.
    def record(entry)
      book = entry.book
      Freemon::LedgerGuard.install(connection)
      latest = latest_version(book, entry)
      content = content_of(entry.id)

      if entry.previously_new_record?
        raise NumberTaken, "journal entry #{entry.id} was given a number that already has a history (#{entry.number})" if latest
      elsif latest.nil?
        raise MissingHistory, "journal entry #{entry.id} was changed but has no history"
      elsif latest.deleted?
        raise MissingHistory, "journal entry #{entry.id} has the number of a deleted entry (#{entry.number})"
      elsif same?(latest.content, content)
        return
      end

      recorded_at = append(book, JOURNAL_ENTRY, entry.number, latest, latest ? "corrected" : "created", content, entry)
      connection.exec_update("UPDATE journal_entries SET entered_at = ? WHERE id = ?", "Entered at", [ recorded_at, entry.id ]) unless latest
    end

    # After an entry was destroyed: its lines are gone, so the version repeats what the latest one held.
    def record_deletion(entry)
      book = entry.book
      Freemon::LedgerGuard.install(connection)
      latest = latest_version(book, entry)
      raise MissingHistory, "journal entry #{entry.id} was deleted but has no history" if latest.nil? || latest.deleted?

      append(book, JOURNAL_ENTRY, entry.number, latest, "deleted", latest.content, entry)
    end

    # After an account was created or saved, however it was made: with its book, with a bank account, on the form.
    def record_account(account)
      Freemon::LedgerGuard.install(connection)
      latest = connection.uncached { account.book.ledger_versions.of(ACCOUNT, account.id).last }
      content = account_content(*connection.uncached { connection.select_rows("#{ACCOUNTS} WHERE accounts.id = ?", "Account", [ account.id ]) }.first.drop(1))

      if account.previously_new_record?
        raise NumberTaken, "account #{account.id} is new but already has a history" if latest
      elsif latest.nil? || latest.deleted?
        raise MissingHistory, "account #{account.id} was changed but has no history"
      elsif latest.content == content
        return
      end

      append(account.book, ACCOUNT, account.id, latest, latest ? "corrected" : "created", content)
    end

    def record_account_deletion(account)
      Freemon::LedgerGuard.install(connection)
      latest = connection.uncached { account.book.ledger_versions.of(ACCOUNT, account.id).last }
      raise MissingHistory, "account #{account.id} was deleted but has no history" if latest.nil? || latest.deleted?

      append(account.book, ACCOUNT, account.id, latest, "deleted", latest.content)
    end

    # What the history and the books disagree on, as [kind, 伝票番号, entry id or account id]: empty when
    # every entry and every account is what its latest version says and none went without one.
    # Anything here was written around the app (or by code that slipped past the models' callbacks).
    def inconsistencies(book) = entry_inconsistencies(book) + account_inconsistencies(book)

    def same?(recorded, current)
      recorded.slice(*COMPARED) == current.slice(*COMPARED) &&
        recorded.fetch("lines").map { |line| line.slice(*COMPARED_IN_A_LINE) } == current.fetch("lines").map { |line| line.slice(*COMPARED_IN_A_LINE) }
    end

    private

    def entry_inconsistencies(book)
      entries = entries_of(book)
      latest, first = connection.uncached do
        [ book.ledger_versions.latest.where(record_type: JOURNAL_ENTRY).index_by(&:record_number),
          book.ledger_versions.where(record_type: JOURNAL_ENTRY, version: 1).index_by(&:record_number) ]
      end
      # Counted once: a book has years of entries.
      times_used = entries.map { |entry| entry[:number] }.tally

      found = entries.filter_map do |entry|
        version = latest[entry[:number]]
        if entry[:number].nil? then [ :no_number, entry[:id] ]
        elsif times_used[entry[:number]] > 1 then [ :number_shared, entry[:number] ]
        elsif version.nil? then [ :no_history, entry[:number] ]
        elsif version.deleted? then [ :recorded_as_deleted, entry[:number] ]
        elsif !same?(version.content, entry[:content]) then [ :differs_from_history, entry[:number] ]
        elsif entry[:entered_at] != (first[entry[:number]].recorded_at if first[entry[:number]]&.event == "created") then [ :entered_at_differs, entry[:number] ]
        end
      end
      found + latest.reject { |number, version| version.deleted? || times_used.key?(number) }.keys.map { |number| [ :gone_without_a_version, number ] }
    end

    def account_inconsistencies(book)
      latest = connection.uncached { book.ledger_versions.latest.where(record_type: ACCOUNT).index_by(&:record_number) }
      accounts = connection.uncached { connection.select_rows("#{ACCOUNTS} WHERE accounts.book_id = ? ORDER BY accounts.id", "Book accounts", [ book.id ]) }

      found = accounts.filter_map do |id, code, name, type|
        version = latest[id]
        if version.nil? then [ :account_without_history, id ]
        elsif version.deleted? then [ :account_recorded_as_deleted, id ]
        elsif version.content != account_content(code, name, type) then [ :account_differs_from_history, id ]
        end
      end
      ids = accounts.to_set(&:first)
      found + latest.reject { |id, version| version.deleted? || ids.include?(id) }.keys.map { |id| [ :account_gone_without_a_version, id ] }
    end

    ACCOUNTS = "SELECT accounts.id, accounts.code, accounts.name, accounts.account_type FROM accounts"

    def account_content(code, name, type) = { "code" => code, "name" => name, "account_type" => ACCOUNT_TYPES.fetch(type) }

    def connection = ApplicationRecord.connection

    def latest_version(book, entry)
      raise MissingHistory, "journal entry #{entry.id} has no number" if entry.number.nil?

      # Never from the query cache: versions are added by statements it doesn't see.
      connection.uncached { book.ledger_versions.of(JOURNAL_ENTRY, entry.number).last }
    end

    HEADINGS = <<~SQL
      SELECT journal_entries.id, journal_entries.number, journal_entries.entered_at, fiscal_years.year, journal_entries.date, journal_entries.description
      FROM journal_entries JOIN fiscal_years ON fiscal_years.id = journal_entries.fiscal_year_id
    SQL
    # In the order of their ids, each with its account's code and name as they are now.
    LINES = <<~SQL
      SELECT journal_entry_lines.journal_entry_id, journal_entry_lines.account_id, accounts.code, accounts.name,
             journal_entry_lines.side, journal_entry_lines.amount
      FROM journal_entry_lines
      JOIN accounts ON accounts.id = journal_entry_lines.account_id
      JOIN journal_entries ON journal_entries.id = journal_entry_lines.journal_entry_id
      JOIN fiscal_years ON fiscal_years.id = journal_entries.fiscal_year_id
    SQL
    OF_THE_ENTRY = "WHERE journal_entries.id = ? ORDER BY journal_entry_lines.id"
    OF_THE_BOOK = "WHERE fiscal_years.book_id = ? ORDER BY journal_entry_lines.id"

    # The entry as the database has it now.
    def content_of(entry_id)
      connection.uncached do
        _, _, _, year, date, description = connection.select_rows("#{HEADINGS} WHERE journal_entries.id = ?", "Entry", [ entry_id ]).first
        content(year, date, description, lines(connection.select_rows("#{LINES} #{OF_THE_ENTRY}", "Entry lines", [ entry_id ])).fetch(entry_id, []))
      end
    end

    # Every entry of the book, as the database has it now.
    def entries_of(book)
      connection.uncached do
        of_the_book = lines(connection.select_rows("#{LINES} #{OF_THE_BOOK}", "Book lines", [ book.id ]))
        headings = connection.select_rows("#{HEADINGS} WHERE fiscal_years.book_id = ? ORDER BY journal_entries.id", "Book entries", [ book.id ])
        headings.map do |id, number, entered_at, year, date, description|
          { id: id, number: number, entered_at: entered_at && Time.find_zone("UTC").parse(entered_at.to_s),
            content: content(year, date, description, of_the_book.fetch(id, [])) }
        end
      end
    end

    def content(year, date, description, lines)
      { "year" => year, "date" => date.to_s, "description" => description, "lines" => lines }
    end

    # { entry id => its lines }, in the order the rows came.
    def lines(rows)
      rows.group_by(&:first).transform_values do |of_the_entry|
        of_the_entry.map do |_, account_id, code, name, side, amount|
          { "account_id" => account_id, "account_code" => code, "account_name" => name, "side" => SIDES.fetch(side), "amount" => amount }
        end
      end
    end

    INSERT = <<~SQL
      INSERT INTO ledger_versions (book_id, record_type, record_number, version, event, content, source_type, source_id, role,
                                   trigger_type, trigger_id, trigger_event, user_id, app_version)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      RETURNING recorded_at
    SQL

    # Adds the version and returns when the database says it was recorded.
    # `recorded_at` is never named: the database's clock sets it.
    # `entry` is the journal entry a version is of, for the record it belongs to; an account has none.
    def append(book, record_type, record_number, latest, event, content, entry = nil)
      cause, cause_event = Context.cause
      values = [ book.id, record_type, record_number, latest ? latest.version + 1 : 1, event, JSON.generate(content),
                 entry&.source_type, entry&.source_id, entry&.role, cause&.class&.name, cause&.id, cause_event, actor&.id, Freemon::Version.current ]
      connection.exec_query(INSERT, "Ledger version", values).rows.first.first
    end
  end
end
