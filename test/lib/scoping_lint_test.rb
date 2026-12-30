# frozen_string_literal: true

require "test_helper"

# Reads the source for the two habits that would let one book see another's
# records, so a slip fails here even where no request test happens to look:
#
#   1. asking a model for records with no book in sight (`Expense.where`,
#      `FiscalYear.find`, `Client.ordered`) instead of going through a book
#      (`Current.book.fiscal_years.find`, `expense.book.accounts`);
#   2. reading Current anywhere but a controller. Models, services, jobs,
#      mailers, components and library code are run by callbacks, rake tasks
#      and jobs too, where there is no request and so no Current.
#
# Both are plain text searches: crude, but they need no knowledge of the code,
# and a deliberate exception is listed below with its reason.
class ScopingLintTest < ActiveSupport::TestCase
  # Everything that belongs to a book, directly or through one of its records.
  MODELS = %w[Book FiscalYear Revenue Expense Deduction SalaryIncome JournalEntry JournalEntryLine Account
              RecurringExpense Client Document DocumentLine BusinessProfile BusinessAddress BankAccount ReceiptScan ReceiptScanItem LedgerVersion].freeze

  # Class methods that read no records: building an unsaved object, enum
  # mappings and labels, and constructors that take the book from a record
  # they are given.
  HARMLESS = %w[new default_name enum_label enum_choices consumption_tax_method_label business_class_label category_choices honorific_choices interval_choices account_type_choices current_year category_name copy_of receipt_from from_expense transaction human_attribute_name model_name name
                categories purchase_channels kinds accounting_methods entity_types account_types deduction_types bookkeepings submissions consumption_tax_methods
                consumption_tax_timings honorifics payment_terms statuses tax_rates].freeze

  # "path: code" => why this one may reach across books.
  ALLOWED = {
    "lib/freemon/demo.rb: def book = Book.order(:id).first" => "the demo's database holds one book, which every visitor shares",
    "app/services/journal_entry_sync.rb: def self.entries_of(source) = JournalEntry.where(source: source)" => "the entries of one given record",
    "app/views/fiscal_years/balance_sheet.rb: JournalEntryLine.joins(:journal_entry).where(journal_entries: { fiscal_year_id: fiscal_years.select(:id) })" =>
      "the lines of the years it is given, which are one book's"
  }.freeze

  SOURCES = Dir[Rails.root.join("{app,lib/freemon}/**/*.{rb,erb}")].freeze
  CALL = /(?<![\w:])(#{MODELS.join("|")})\.([a-z_]+[?!]?)/

  test "no code asks a model for records without going through a book" do
    used = []
    offenses = each_line.filter_map do |path, number, line|
      next unless line.scan(CALL).any? { |_model, method| HARMLESS.exclude?(method) && !method.end_with?("_label") } # a label reads no records

      allowance = ALLOWED.keys.find { |entry| entry.start_with?("#{path}: ") && line.include?(entry.delete_prefix("#{path}: ")) }
      used << allowance if allowance
      "#{path}:#{number}: #{line.strip}" unless allowance
    end

    assert_empty offenses, <<~MESSAGE
      These lines ask a model for records with no book in sight, so they would see every user's data.
      Go through the book (Current.book.… in a controller, record.book.… elsewhere), or list the line in
      ScopingLintTest::ALLOWED with the reason it is safe.
    MESSAGE
    assert_empty ALLOWED.keys - used, "These exceptions no longer match any line; remove them from ScopingLintTest::ALLOWED."
  end

  test "only controllers and the layout read Current" do
    offenses = each_line.filter_map do |path, number, line|
      next if path.start_with?("app/controllers/") || path == "app/views/layouts/application.html.erb" || path == "app/models/current.rb"

      "#{path}:#{number}: #{line.strip}" if line.match?(/(?<![\w:])Current\./)
    end

    assert_empty offenses, <<~MESSAGE
      Current is only set during a request. Code that also runs from callbacks, jobs and rake tasks takes
      the book from the record it is working on (expense.book), or is handed it as an argument.
    MESSAGE
  end

  private

  # [relative path, line number, line] for every line of code, comments left out.
  def each_line
    SOURCES.flat_map do |file|
      path = Pathname(file).relative_path_from(Rails.root).to_s
      File.readlines(file).each_with_index.filter_map do |line, index|
        [ path, index + 1, line ] unless line.strip.start_with?("#")
      end
    end
  end
end
