# frozen_string_literal: true

require "test_helper"
require "open3"

# The triggers that keep the history append-only, and the three things that
# could leave a database without them: db/schema.rb (which can't hold a
# trigger), the demo's reset, and code that drops them.
class Freemon::LedgerGuardTest < ActiveSupport::TestCase
  FRESH = "test/support/ledger_history/fresh_database_probe.rb"
  UNCHANGED = "a recorded version is never changed"
  UNDELETED = "a recorded version is never deleted"
  UNREPLACED = "a recorded version is never replaced"
  IN_ORDER = "the versions of a record are added in order, one at a time"

  teardown { Rails.configuration.x.demo = false }

  # This database was made by db:schema:load, like every test database, so it
  # starts without triggers: the first version to be written brings them.
  test "the first write installs the triggers, in a database loaded from the schema" do
    assert_empty Freemon::LedgerGuard.names(connection)

    record_a_version

    assert_equal Freemon::LedgerGuard::TRIGGERS.keys.sort, Freemon::LedgerGuard.names(connection).sort
  end

  test "a recorded version can't be updated or deleted" do
    version = record_a_version

    assert_refused UNCHANGED, "UPDATE ledger_versions SET event = 'deleted' WHERE id = #{version.id}"
    assert_refused UNCHANGED, "UPDATE ledger_versions SET recorded_at = '2020-01-01' WHERE id = #{version.id}"
    assert_refused UNDELETED, "DELETE FROM ledger_versions WHERE id = #{version.id}"
    assert_refused UNDELETED, "DELETE FROM ledger_versions"
    assert_raises(ActiveRecord::StatementInvalid) { connection.transaction(requires_new: true) { book.ledger_versions.delete_all } }
    assert_raises(ActiveRecord::StatementInvalid) { connection.transaction(requires_new: true) { book.ledger_versions.update_all(event: "deleted") } }
  end

  test "a recorded version can't be replaced: by its id, by its record and version, or by an upsert of either" do
    version = record_a_version
    another_record = values(999, 1)
    same_record = values(version.record_number, 1)

    assert_refused UNREPLACED, "INSERT OR REPLACE INTO ledger_versions (id, #{COLUMNS}) VALUES (#{version.id}, #{another_record})"
    assert_refused [ UNREPLACED, IN_ORDER ], "REPLACE INTO ledger_versions (id, #{COLUMNS}) VALUES (#{version.id}, #{same_record})" # both triggers object
    assert_refused IN_ORDER, "INSERT OR REPLACE INTO ledger_versions (#{COLUMNS}) VALUES (#{same_record})"
    assert_refused IN_ORDER, "INSERT INTO ledger_versions (#{COLUMNS}) VALUES (#{same_record}) " \
                             "ON CONFLICT (book_id, record_type, record_number, version) DO UPDATE SET event = 'deleted'"
    assert_refused UNREPLACED, "INSERT INTO ledger_versions (id, #{COLUMNS}) VALUES (#{version.id}, #{another_record}) ON CONFLICT (id) DO UPDATE SET event = 'deleted'"
    assert_refused UNREPLACED, "INSERT INTO ledger_versions (id, #{COLUMNS}) VALUES (#{version.id}, #{another_record}) ON CONFLICT DO NOTHING"

    row = { id: version.id, book_id: book.id, record_type: "journal_entry", record_number: 999, version: 1, event: "created", content: {} }
    [ -> { LedgerVersion.upsert(row) }, -> { LedgerVersion.upsert(row.except(:id).merge(record_number: version.record_number), unique_by: :index_ledger_versions_on_record_and_version) },
      -> { LedgerVersion.insert(row) } ].each do |write|
      assert_raises(ActiveRecord::StatementInvalid) { connection.transaction(requires_new: true) { write.call } }
    end
    assert_equal @recorded, recorded
  end

  test "versions of a record are added in order: none skipped, none repeated, and a first version is the first" do
    version = record_a_version

    assert_refused IN_ORDER, "INSERT INTO ledger_versions (#{COLUMNS}) VALUES (#{values(version.record_number, 3)})"
    assert_refused IN_ORDER, "INSERT INTO ledger_versions (#{COLUMNS}) VALUES (#{values(version.record_number, 1)})"
    assert_refused IN_ORDER, "INSERT INTO ledger_versions (#{COLUMNS}) VALUES (#{values(999, 2)})"
    assert_raises(ActiveRecord::StatementInvalid) { connection.transaction(requires_new: true) { connection.execute("INSERT INTO ledger_versions (#{COLUMNS}) VALUES (#{values(version.record_number, 2).sub("'created'", "'rewritten'")})") } }

    connection.execute("INSERT INTO ledger_versions (#{COLUMNS}) VALUES (#{values(version.record_number, 2)})") # the next one is taken
    assert_equal [ 1, 2 ], book.ledger_versions.of("journal_entry", version.record_number).map(&:version)
    journal_tampered_with
  end

  # --- the demo

  test "the demo installs no triggers, so its reset can delete the history with everything else" do
    Rails.configuration.x.demo = true
    record_a_version

    assert_empty Freemon::LedgerGuard.names(connection)
    Freemon::Demo.reset!
    assert_operator LedgerVersion.count, :>, 0, "the sample data's own history"
    assert_equal [ Freemon::Demo.book.id ], LedgerVersion.distinct.pluck(:book_id)
  end

  # --- a database made from db/schema.rb, as a new install's is

  test "a freshly prepared database has the triggers from its first boot, refuses every rewrite, and can't be reset as a demo" do
    result = fresh_database

    assert_equal({ "triggers" => Freemon::LedgerGuard::TRIGGERS.keys.sort, "versions" => 0 }, result["at_boot"], "before anything was written")
    assert_equal({ "update" => UNCHANGED, "delete" => UNDELETED, "replace_by_id" => UNREPLACED, "replace_by_record" => IN_ORDER,
                   "upsert_by_record" => IN_ORDER, "upsert_by_id" => UNREPLACED, "out_of_sequence" => IN_ORDER },
                 result["answers"].transform_values { |answer| answer.split(": ", 2).last })
    assert result["unchanged"]
    # DEMO_MODE set on real books by mistake: the reset fails on the history and takes nothing with it.
    assert_includes result["reset"], UNDELETED
    assert_equal [ 1, 1, 1, 1, 1, 24 ], result["after_reset"] # the user, the book, the expense, its entry, its version, and the accounts' versions
    assert_equal Freemon::LedgerGuard::TRIGGERS.keys.sort, result["triggers"]
    assert_empty result["inconsistencies"]
  end

  # --- the source

  test "no code drops or disables the triggers, or rewrites the history" do
    forbidden = /DROP\s+TRIGGER|recursive_triggers|writable_schema|(UPDATE|DELETE\s+FROM|REPLACE\s+INTO|DROP\s+TABLE(\s+IF\s+EXISTS)?)\s+"?ledger_versions|drop_table\s*\(?\s*:ledger_versions/i
    offenses = code_lines("{app,lib,db,config,bin}/**/*").select { |_path, _number, line| line.match?(forbidden) }

    assert_empty offenses.map { |path, number, line| "#{path}:#{number}: #{line.strip}" }, "The history is only ever added to, and its triggers are never taken away."
  end

  # Crude, like ScopingLintTest: a write that skips JournalEntry's callbacks leaves no version.
  # What the text can't see, the check at the end of every test does (assert_journal_matches_its_history).
  ALLOWED_WRITES = {
    "app/services/journal_entry_sync.rb: existing.delete(entry)" => "takes it off a list in memory",
    "app/views/journal_entries/edit.rb: button_to t(\"common.delete\"), fiscal_year_journal_entry_path(@fiscal_year, @journal_entry)," =>
      "the 削除 button's label and address: the controller destroys the entry itself",
    "app/services/journal_entry_sync.rb: return entry.tap { entry.update_columns(role: posting.role) }" => "the role is not part of what an entry says"
  }.freeze

  test "no code writes journal entries or their lines around their callbacks" do
    skipping = /\b(delete_all|update_all|update_columns?|insert_all!?|upsert_all|upsert|insert!?|touch)\b|\.delete\b(?!_)/
    about_the_journal = /JournalEntry|journal_entr|\blines\b|\bentry\b|\bentries\b/
    used = []
    offenses = code_lines("{app,lib}/**/*.{rb,rake}").filter_map do |path, number, line|
      next unless line.match?(skipping) && line.match?(about_the_journal)

      allowance = ALLOWED_WRITES.keys.find { |entry| entry.start_with?("#{path}: ") && line.include?(entry.delete_prefix("#{path}: ")) }
      used << allowance if allowance
      "#{path}:#{number}: #{line.strip}" unless allowance
    end

    assert_empty offenses, "These lines write the journal without its history. Save or destroy the entry itself, or list the line in ALLOWED_WRITES with the reason."
    assert_empty ALLOWED_WRITES.keys - used, "These exceptions no longer match any line."
  end

  private

  COLUMNS = "book_id, record_type, record_number, version, event, content"

  def connection = ActiveRecord::Base.connection

  def values(record_number, version) = "#{book.id}, 'journal_entry', #{record_number}, #{version}, 'created', '{}'"

  def recorded = connection.select_rows("SELECT * FROM ledger_versions ORDER BY id")

  def record_a_version
    book.fiscal_years.create!(year: 2028).expenses.create!(description: "設備", amount: 10_000, date: Date.new(2028, 1, 31))
    @recorded = recorded
    book.ledger_versions.of_entries.sole
  end

  # The statement fails with the trigger's message (one of them, where two triggers object), and leaves every version as it was.
  def assert_refused(message, sql)
    error = assert_raises(ActiveRecord::StatementInvalid, sql) { connection.transaction(requires_new: true) { connection.execute(sql) } }
    assert Array(message).any? { |expected| error.message.include?(expected) }, "#{sql}\n#{error.message}"
    assert_equal @recorded, recorded, sql
  end

  # [path, line number, line] of the files matching the glob, comments left out.
  def code_lines(glob)
    Dir[Rails.root.join(glob)].select { |file| File.file?(file) && File.extname(file).in?(%w[.rb .rake .erb .yml .sql]) || File.dirname(file).end_with?("/bin") && File.file?(file) }.flat_map do |file|
      path = Pathname(file).relative_path_from(Rails.root).to_s
      File.readlines(file).each_with_index.filter_map { |line, index| [ path, index + 1, line ] unless line.strip.start_with?("#") }
    end
  end

  # db:prepare, then a boot, in production with its databases in a scratch folder.
  def fresh_database
    Dir.mktmpdir do |dir|
      cleared = %w[DEMO_MODE FREEMON_HOST DATABASE_URL SMTP_ADDRESS OPEN_SIGNUP].to_h { |name| [ name, nil ] }
      environment = cleared.merge("RAILS_ENV" => "production", "SECRET_KEY_BASE" => "x" * 64, "RAILS_LOG_LEVEL" => "fatal", "STORAGE_DIR" => dir)
      output, status = Open3.capture2e(environment, "bin/rails", "db:prepare", chdir: Rails.root.to_s)
      assert status.success?, "db:prepare failed:\n#{output}"
      assert_empty SQLite3::Database.new(File.join(dir, "production.sqlite3")).execute("SELECT name FROM sqlite_master WHERE type = 'trigger'"),
                   "the schema alone brings no trigger"
      output, status = Open3.capture2e(environment, "bin/rails", "runner", FRESH, chdir: Rails.root.to_s)
      assert status.success?, "the probe failed:\n#{output}"
      JSON.parse(output[/\{.*\}/m])
    end
  end
end
