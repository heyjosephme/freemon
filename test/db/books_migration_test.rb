# frozen_string_literal: true

require "test_helper"
require "open3"

# The move of a single-user database into one user and one book. Each dump
# under test/fixtures/files/books_migration is a database from before books
# (see test/support/books_migration/build_snapshot.rb); probe.rb loads it into
# a scratch database, migrates it with today's migrations and reports what it
# finds. Nothing may differ from what the same probe printed before books
# existed: every row, every link, the ledger, the tax results and the reports
# (but for what later migrations are meant to change, which probe.rb lists).
class BooksMigrationTest < ActiveSupport::TestCase
  PROBE = "test/support/books_migration/probe.rb"
  TAMPER_PROBE = "test/support/books_migration/tamper_probe.rb"

  # The schema the personal instance had when books arrived, and the last one without them.
  SNAPSHOTS = %w[20261121024040 20261213070000].freeze
  OWNED = %w[fiscal_years accounts recurring_expenses clients documents business_profiles receipt_scans].freeze

  SNAPSHOTS.each do |version|
    test "a database at schema #{version} keeps its rows, links, ledger and reports" do
      expected = JSON.parse(file_fixture("books_migration/expected_#{version}.json").read)
      actual = migrated(version)

      expected.each_key { |section| assert_equal expected[section], actual[section], "#{section} changed" }
    end

    test "a database at schema #{version} ends up under one user and one book" do
      books = migrated(version).fetch("books")

      assert_equal [ [ 1, "owner@freemon.localhost" ] ], books["users"]
      assert_equal 0, books["unverified_users"] # so the owner is never asked to confirm the placeholder address
      user_id, name, entity_type = books["books"].sole.values_at(1, 2, 3)
      assert_equal [ 1, 0 ], [ user_id, entity_type ] # the owner's, 個人事業主
      assert_equal (version == "20261213070000" ? "フリーモン制作室" : "帳簿"), name # the 屋号, once there is one

      book_id = books["books"].sole.first
      OWNED.each { |table| assert_includes [ [ book_id ], [] ], books["book_ids"][table], "#{table} isn't all in the one book" }
      assert_equal [ book_id ], books["book_ids"]["fiscal_years"]
      assert_equal 0, books["foreign_key_violations"]
    end
  end

  test "a database with no data gets the tables but no user and no book" do
    Dir.mktmpdir do |dir|
      empty = File.join(dir, "empty.sql")
      File.write(empty, file_fixture("books_migration/before_20261213070000.sql").read.lines.reject { |line|
        line.start_with?("INSERT INTO") && !line.start_with?("INSERT INTO schema_migrations", "INSERT INTO ar_internal_metadata")
      }.join)
      result = run_probe(PROBE, dump: empty)

      assert_equal [ [], [] ], result.fetch("books").values_at("users", "books")
      assert_equal 0, result["counts"]["fiscal_years"]
    end
  end

  test "a row that already pointed at nothing doesn't stop the migration, and is left as it was" do
    Dir.mktmpdir do |dir|
      dump = File.join(dir, "orphan.sql")
      orphan = "INSERT INTO deductions (fiscal_year_id, deduction_type, amount, created_at, updated_at) VALUES (9999, 0, 1, '2026-01-01', '2026-01-01');"
      File.write(dump, file_fixture("books_migration/before_20261121024040.sql").read.sub(/^COMMIT;\s*\z/, "#{orphan}\nCOMMIT;\n"))
      result = run_probe(PROBE, dump: dump)

      assert_equal 6, result["counts"]["deductions"] # the five real ones and the orphan
      assert_equal 1, result["books"]["foreign_key_violations"] # the one it came with, no more
      assert_equal 1, result["books"]["books"].size
    end
  end

  # The safety net: the migration reads everything back before it finishes.
  test "if a row goes missing on the way, the migration refuses and the database is as it was" do
    result = run_probe(TAMPER_PROBE, "20261121024040")

    assert_match(/revenues changed during the migration \(41 rows before, 40 after, 1 of the original rows missing or altered\)/, result["error"])
    assert_equal [ 41, 41 ], result.values_at("revenues_before", "revenues_after") # the lost row is back
    assert_equal [ 0, 0 ], result.values_at("users", "books_table") # no owner, no books table
    assert_not_includes result["fiscal_year_columns"], "book_id"
    assert_equal 2026_12_14_063617, result["version"] # still waiting to be migrated
  end

  private

  # One migration per snapshot, shared by the tests that look at its result.
  def migrated(version) = (@@migrated ||= {})[version] ||= run_probe(PROBE, version)

  def run_probe(probe, version = nil, dump: file_fixture("books_migration/before_#{version}.sql").to_s)
    Dir.mktmpdir do |dir|
      environment = { "RAILS_ENV" => "test", "DATABASE_URL" => "sqlite3:#{File.join(dir, "books.sqlite3")}" }
      output, errors, status = Open3.capture3(environment, "bin/rails", "runner", probe, dump, chdir: Rails.root.to_s)
      assert status.success?, "the probe failed:\n#{errors}"
      JSON.parse(output)
    end
  end
end
