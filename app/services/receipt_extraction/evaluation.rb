# frozen_string_literal: true

require "csv"

module ReceiptExtraction
  # The evaluation harness behind `bin/rails receipts:eval`: runs every file in
  # a folder through the pipeline and scores each labelled field against a
  # hand-written ground-truth CSV. Nothing is saved to the database, and the
  # duplicate check is off (there are no real books to compare with).
  #
  # The number it exists for: of the fields the model got wrong, how many did
  # stage 3 flag? An unflagged error is the one a person would not look at.
  class Evaluation
    GROUND_TRUTH = "ground_truth.csv"
    # A cell holding this means "this field must come back empty"; a blank
    # cell means "not labelled" and isn't scored.
    MUST_BE_EMPTY = "-"
    FIELDS = %w[date total vendor registration_number category amount_10 amount_8].freeze
    # The stage 3 verdict that covers each field. The category is the model's
    # guess and has no rule, so it's scored but can't be flagged.
    CHECKS = { "date" => "date", "total" => "total", "vendor" => "vendor_name",
               "registration_number" => "registration_number",
               "amount_10" => "tax_lines", "amount_8" => "tax_lines" }.freeze
    IGNORED_FILES = /\A\.|\.(csv|md|json|txt)\z/i
    COMPANY_WORDS = /株式会社|有限会社|合同会社|\(株\)|\(有\)|\(同\)/

    class InvalidGroundTruth < StandardError; end

    attr_reader :dir

    def initialize(dir:, provider:, today: Date.current, progress: nil)
      @dir = dir
      @provider = provider
      @today = today
      @progress = progress
    end

    # Checks the labels before any file is sent, so a typo doesn't cost a run.
    def run
      truth = self.class.load_ground_truth(File.join(dir, GROUND_TRUTH))
      files = Dir.children(dir).select { |name| File.file?(File.join(dir, name)) && !name.match?(IGNORED_FILES) }.sort
      absent = truth.keys - files
      raise InvalidGroundTruth, "#{GROUND_TRUTH} lists files that aren't in #{dir}: #{absent.join(", ")}" if absent.any?

      started_at = Time.current
      results = files.each_with_index.map do |name, index|
        @progress&.call("[#{index + 1}/#{files.size}] #{name}")
        evaluate(name, truth[name])
      end

      run = { "started_at" => started_at.iso8601, "dir" => dir.to_s, "provider" => @provider.name,
              "model" => @provider.model, "effort" => @provider.effort,
              "prompt_version" => Schema::PROMPT_VERSION, "files" => results }
      run.merge("summary" => self.class.summarize(run))
    end

    # file name => one Hash per receipt in that file (field => expected value,
    # nil for "must be empty"; unlabelled fields are absent).
    def self.load_ground_truth(path)
      raise InvalidGroundTruth, "#{path} not found" unless File.file?(path)

      errors = []
      table = CSV.read(path, headers: true, encoding: "bom|utf-8")
      unknown = table.headers.compact - [ "file", *FIELDS ]
      errors << "unknown columns: #{unknown.join(", ")}" if unknown.any?
      errors << "no file column" unless table.headers.include?("file")

      truth = Hash.new { |hash, file| hash[file] = [] }
      table.each.with_index(2) do |row, line|
        file = row["file"].to_s.strip
        next errors << "line #{line}: no file name" if file.empty?

        truth[file] << FIELDS.each_with_object({}) do |field, expected|
          cell = row[field].to_s.strip
          next if cell.empty?

          expected[field] = cell == MUST_BE_EMPTY ? nil : parse_cell(field, cell)
        rescue ArgumentError => e
          errors << "line #{line}: #{field} #{e.message}"
        end
      end
      raise InvalidGroundTruth, "#{path}:\n  #{errors.join("\n  ")}" if errors.any?

      truth
    end

    def self.parse_cell(field, cell)
      case field
      when "date"
        Date.strptime(cell.tr("/", "-"), "%Y-%m-%d").iso8601
      when "total", "amount_10", "amount_8"
        digits = cell.unicode_normalize(:nfkc).delete("¥,円 ")
        digits.match?(/\A\d+\z/) ? digits.to_i : raise(ArgumentError, "isn't a whole number of yen: #{cell}")
      when "category"
        ExpenseImport::CATEGORIES[cell.unicode_normalize(:nfkc).downcase] or raise(ArgumentError, "isn't a category: #{cell}")
      else
        cell
      end
    rescue Date::Error
      raise ArgumentError, "isn't a date (YYYY-MM-DD): #{cell}"
    end

    def self.summarize(run)
      files = run["files"]
      scores = files.flat_map { |file| file["scores"].map { |score| score.merge("file" => file["file"]) } }
      checkable = scores.select { |score| CHECKS.key?(score["field"]) }
      wrong = checkable.reject { |score| score["correct"] }
      right = checkable.select { |score| score["correct"] }
      input, output = %w[input_tokens output_tokens].map { |key| files.sum { |file| file[key].to_i } }

      {
        "files" => files.size,
        "statuses" => files.map { |file| file["status"] }.tally,
        "unlabelled_files" => files.reject { |file| file["labelled"] }.map { |file| file["file"] },
        "fields" => FIELDS.to_h do |field|
          of_field = scores.select { |score| score["field"] == field }
          [ field, { "labelled" => of_field.size, "correct" => of_field.count { |score| score["correct"] } } ]
        end,
        "wrong" => wrong.size,
        "wrong_flagged" => wrong.count { |score| score["flagged"] },
        "unflagged_errors" => wrong.reject { |score| score["flagged"] },
        "correct" => right.size,
        "false_alarms" => right.count { |score| score["check"] == "suspect" },
        "misses" => scores.reject { |score| score["correct"] },
        "input_tokens" => input,
        "output_tokens" => output,
        "duration_ms" => files.sum { |file| file["duration_ms"].to_i }
      }
    end

    private

    def evaluate(name, rows)
      scan = Pipeline.new(provider: @provider, today: @today, duplicates: false)
        .call(File.binread(File.join(dir, name)), filename: name)
      items = scan.items.to_a

      { "file" => name, "labelled" => rows.present?, "status" => scan.status, "failure_reason" => scan.failure_reason,
        "image_type" => scan.image_type, "duration_ms" => scan.duration_ms,
        "input_tokens" => scan.input_tokens, "output_tokens" => scan.output_tokens,
        "raw_response" => scan.raw_response,
        "receipts" => items.map { |item| { "extracted" => item.extracted, "checks" => item.checks } },
        "scores" => Array(rows).each_with_index.flat_map { |row, index| score(row, index, items[index], scan) } }
    end

    def score(row, index, item, scan)
      row.map do |field, expected|
        base = { "receipt" => index, "field" => field, "expected" => expected }
        # No receipt came back for this row: every label is a miss, and a
        # visible one (the scan itself says it found nothing).
        next base.merge("actual" => nil, "correct" => false, "check" => "no_receipt", "flagged" => true,
                        "note" => scan.failure_reason || "image_type: #{scan.image_type}") unless item

        actual = actual_value(field, item.extracted)
        correct = same?(field, expected, actual)
        check = item.checks.dig(CHECKS[field], "status") if CHECKS[field]
        base.merge("actual" => actual, "correct" => correct, "check" => check,
                   "flagged" => !correct && %w[suspect missing].include?(check),
                   "note" => (item.checks.dig(CHECKS[field], "reason") if CHECKS[field]))
      end
    end

    def actual_value(field, receipt)
      case field
      when "vendor" then receipt["vendor_name"]
      when "category" then receipt.dig("suggestion", "category")
      when "amount_10", "amount_8"
        rate = field.delete_prefix("amount_")
        Array(receipt["tax_lines"]).find { |line| line["rate"] == rate }&.fetch("amount", nil)
      else receipt[field]
      end
    end

    def same?(field, expected, actual)
      return actual.to_s.strip.empty? if expected.nil?
      return false if actual.nil?

      case field
      when "vendor"
        a, b = [ expected, actual ].map { |name| name.unicode_normalize(:nfkc).gsub(COMPANY_WORDS, "").gsub(/\s/, "").downcase }
        a.present? && b.present? && (a.include?(b) || b.include?(a))
      when "registration_number"
        [ expected, actual ].map { |number| number.unicode_normalize(:nfkc).gsub(/[\s\-]/, "").upcase }.uniq.one?
      else
        expected == actual
      end
    end
  end
end
