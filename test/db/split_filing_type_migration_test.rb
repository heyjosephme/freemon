# frozen_string_literal: true

require "test_helper"
require Rails.root.join("db/migrate/20261215120000_split_filing_type_into_year_settings")

# filing_type (blue_65 / blue_10 / white) becomes 青色・記帳方式・提出方法, and every year's
# 消費税 method starts unset. Run down and up inside the test's transaction (SQLite's DDL
# is transactional), on rows written with SQL, so no model's idea of the columns is used.
class SplitFilingTypeMigrationTest < ActiveSupport::TestCase
  MIGRATION = SplitFilingTypeIntoYearSettings

  teardown { FiscalYear.reset_column_information }

  test "blue_65 → 青色 + 複式簿記 + e-Tax, blue_10 → 青色 + 簡易簿記, white → 白色; 消費税 unset" do
    connection = ActiveRecord::Base.connection
    quietly { MIGRATION.new.migrate(:down) }
    assert connection.column_exists?(:fiscal_years, :filing_type)
    assert_not connection.column_exists?(:fiscal_years, :blue_return)

    { 2024 => 0, 2025 => 1, 2026 => 2 }.each do |year, filing_type|
      connection.execute(<<~SQL)
        INSERT INTO fiscal_years (book_id, year, filing_type, consumption_tax_timing, created_at, updated_at)
        VALUES (#{book.id}, #{year}, #{filing_type}, 1, '2026-12-01', '2026-12-01')
      SQL
    end
    quietly { MIGRATION.new.migrate(:up) }

    assert_not connection.column_exists?(:fiscal_years, :filing_type)
    rows = connection.select_rows(<<~SQL)
      SELECT year, blue_return, bookkeeping, submission, consumption_tax_method, simplified_business_class, consumption_tax_timing
      FROM fiscal_years WHERE book_id = #{book.id} ORDER BY year
    SQL
    assert_equal [ [ 2024, 1, 0, 0, nil, nil, 1 ], [ 2025, 1, 1, 0, nil, nil, 1 ], [ 2026, 0, 0, 0, nil, nil, 1 ] ], rows

    FiscalYear.reset_column_information
    assert_equal [ 650_000, 100_000, 0 ], book.fiscal_years.order(:year).map(&:blue_deduction_limit)
  end

  private

  def quietly(&) = ActiveRecord::Migration.suppress_messages(&)
end
