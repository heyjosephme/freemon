# frozen_string_literal: true

require "test_helper"
require "open3"

# bin/freemon bringing a personal instance up to date, end to end, on a copy:
# FREEMON_HOME points at a scratch folder holding a database from before books
# (the schema the real instance had). Nothing here touches a real instance.
class Freemon::LauncherTest < ActiveSupport::TestCase
  setup do
    @home = Dir.mktmpdir
    FileUtils.mkdir_p(File.join(@home, "storage", "ab", "cd"))
    FileUtils.mkdir_p(File.join(@home, "tls"))
    File.write(File.join(@home, "secret_key_base"), SecureRandom.hex(64))
    File.write(File.join(@home, "tls", "cert.pem"), "not needed to migrate")
    File.write(File.join(@home, "tls", "key.pem"), "not needed to migrate")
    File.write(File.join(@home, "storage", "ab", "cd", "abcd1234"), "a receipt")
    @database = File.join(@home, "storage", "production.sqlite3")
  end

  teardown do
    FileUtils.remove_entry(@home)
  end

  test "updating backs the data up, moves it into the owner's book, and is quiet the second time" do
    SQLite3::Database.new(@database) { |db| db.execute_batch(file_fixture("books_migration/before_20261121024040.sql").read) }

    output = freemon("update")

    snapshot = Dir[File.join(@home, "backups", "*-before-update")].sole
    assert_includes output, "Backed up first to #{snapshot}"
    assert_includes output, "Your data is up to date."

    # The snapshot is the database as it was, with the stored files.
    assert_equal 0, value(File.join(snapshot, "database.sqlite3"), "SELECT COUNT(*) FROM sqlite_master WHERE name IN ('users', 'books')")
    assert_equal 41, value(File.join(snapshot, "database.sqlite3"), "SELECT COUNT(*) FROM revenues")
    assert_equal "a receipt", File.read(File.join(snapshot, "storage", "ab", "cd", "abcd1234"))

    # The live database: everything it had, under one user and one book.
    assert_equal "owner@freemon.localhost", value(@database, "SELECT email_address FROM users")
    assert_equal [ 1, 1 ], [ value(@database, "SELECT COUNT(*) FROM users"), value(@database, "SELECT COUNT(*) FROM books") ]
    # 116 entries as they were, and the collection of each of the 41 sales (AddMoneyAccountsAndCollections).
    assert_equal [ 41, 60, 157 ], %w[revenues expenses journal_entries].map { |table| value(@database, "SELECT COUNT(*) FROM #{table}") }
    assert_equal 0, value(@database, "SELECT COUNT(*) FROM fiscal_years WHERE book_id IS NOT (SELECT id FROM books)")

    # Nothing to migrate now, so no second snapshot.
    assert_not_includes freemon("update"), "Backed up"
    assert_equal [ snapshot ], Dir[File.join(@home, "backups", "*")]
    assert_equal 1, value(@database, "SELECT COUNT(*) FROM users")
  end

  test "a new instance gets its owner and an empty book, with nothing to back up" do
    output = freemon("update")

    assert_not_includes output, "Backed up"
    assert_empty Dir[File.join(@home, "backups", "*")]
    assert_equal "owner@freemon.localhost", value(@database, "SELECT email_address FROM users")
    assert_equal [ 1, 0, ChartOfAccounts::DEFAULTS.size ], [ "books", "fiscal_years", "accounts" ].map { |table| value(@database, "SELECT COUNT(*) FROM #{table}") }
  end

  private

  # RAILS_ENV and the database come from the launcher, as they do for a person at a terminal.
  def freemon(*arguments)
    environment = { "FREEMON_HOME" => @home, "RAILS_ENV" => nil, "DATABASE_URL" => nil, "DEMO_MODE" => nil, "FREEMON_HOST" => nil }
    output, status = Open3.capture2e(environment, "bin/freemon", *arguments, chdir: Rails.root.to_s)
    assert status.success?, "bin/freemon #{arguments.join(" ")} failed:\n#{output}"
    output
  end

  def value(database, sql)
    SQLite3::Database.new(database, readonly: true) { |db| return db.get_first_value(sql) }
  end
end
