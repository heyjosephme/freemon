# frozen_string_literal: true

require "test_helper"
require "open3"

# The move of a single-user database into one user and one book. Each dump
# under test/fixtures/files/books_migration is a database from before books
# (see test/support/books_migration/build_snapshot.rb); probe.rb loads it into
# a scratch database, migrates it with today's migrations and reports what it
# finds. Nothing may differ from what the same probe printed before books
# existed: every row, every link, the ledger, the tax results and the reports.
class BooksMigrationTest < ActiveSupport::TestCase
  PROBE = "test/support/books_migration/probe.rb"

  # The schema the personal instance had when books arrived, and the last one without them.
  SNAPSHOTS = %w[20261121024040 20261213070000].freeze

  SNAPSHOTS.each do |version|
    test "a database at schema #{version} keeps its rows, links, ledger and reports" do
      expected = JSON.parse(file_fixture("books_migration/expected_#{version}.json").read)
      actual = migrate(version)

      expected.each_key { |section| assert_equal expected[section], actual[section], "#{section} changed" }
    end
  end

  private

  def migrate(version)
    Dir.mktmpdir do |dir|
      environment = { "RAILS_ENV" => "test", "DATABASE_URL" => "sqlite3:#{File.join(dir, "books.sqlite3")}" }
      dump = file_fixture("books_migration/before_#{version}.sql").to_s
      output, errors, status = Open3.capture3(environment, "bin/rails", "runner", PROBE, dump, chdir: Rails.root.to_s)
      assert status.success?, "the migration failed:\n#{errors}"
      JSON.parse(output)
    end
  end
end
