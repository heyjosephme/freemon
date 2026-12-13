# frozen_string_literal: true

require "test_helper"
require "support/receipt_extraction_helper"

# Scored against test/fixtures/files/receipt_eval: six files, their labels,
# and in responses.json what the model "answered" for each (replayed, so no
# network). The fixture is built to hit each outcome once:
#
#   01_clean            everything right
#   02_misread_total    total wrong but its printed text right: flagged
#   03_misread_date     the day misread in text and value alike: unflagged;
#                       a 登録番号 one digit short: flagged
#   04_two_receipts     two rows for one file; a correct date stage 3 can't
#                       confirm (a false alarm); a field that must be empty
#   05_flyer            not a receipt, and not labelled
#   06_thumbnail        too small, so rejected before the model
class ReceiptExtraction::EvaluationTest < ActiveSupport::TestCase
  include ReceiptExtractionHelper

  Evaluation = ReceiptExtraction::Evaluation

  setup do
    @dir = file_fixture("receipt_eval").to_s
    replay = ReceiptExtraction::ReplayProvider.new(JSON.parse(File.read(File.join(@dir, "responses.json"))))
    @run = Evaluation.new(dir: @dir, provider: replay, today: Date.new(2026, 12, 13)).run
    @summary = @run["summary"]
  end

  test "runs every receipt file in the folder, and only those" do
    assert_equal %w[01_clean.jpg 02_misread_total.jpg 03_misread_date.heic 04_two_receipts.jpg 05_flyer.jpg 06_thumbnail.png],
                 @run["files"].map { |file| file["file"] }
    assert_equal({ "extracted" => 5, "rejected" => 1 }, @summary["statuses"])
    assert_equal [ "05_flyer.jpg" ], @summary["unlabelled_files"]
    assert_equal [ "replay", "claude-opus-5-5", "medium", ReceiptExtraction::Schema::PROMPT_VERSION ],
                 @run.values_at("provider", "model", "effort", "prompt_version")
  end

  test "accuracy per field counts labelled cells only" do
    assert_equal(
      { "date" => [ 4, 6 ], "total" => [ 4, 6 ], "vendor" => [ 5, 5 ], "registration_number" => [ 2, 3 ],
        "category" => [ 2, 3 ], "amount_10" => [ 2, 3 ], "amount_8" => [ 2, 2 ] },
      @summary["fields"].transform_values { |counts| counts.values_at("correct", "labelled") }
    )
  end

  test "the headline: which wrong fields stage 3 flagged, and which it didn't" do
    # Wrong, among the fields stage 3 has a rule for: 02 total and amount_10,
    # 03 date and 登録番号, 06 date and total. The category miss doesn't count.
    assert_equal [ 6, 4 ], @summary.values_at("wrong", "wrong_flagged")
    assert_equal [ %w[02_misread_total.jpg amount_10], %w[03_misread_date.heic date] ],
                 @summary["unflagged_errors"].map { |score| score.values_at("file", "field") }
  end

  test "false alarms are correct fields that stage 3 called suspect" do
    # 04's second receipt: the date is right, but "12/05" has no year to confirm it.
    assert_equal [ 19, 1 ], @summary.values_at("correct", "false_alarms")
  end

  test "each score carries expected, actual and the verdict" do
    total = score("02_misread_total.jpg", "total")
    assert_equal [ 3520, 3250, false, "suspect", true ], total.values_at("expected", "actual", "correct", "check", "flagged")
    assert_match "3520", total["note"]

    date = score("03_misread_date.heic", "date")
    assert_equal [ "2026-11-03", "2026-11-08", false, "ok", false ], date.values_at("expected", "actual", "correct", "check", "flagged")
  end

  test "the vendor matches loosely, the category by its label" do
    # Labelled 山田文具; the model read 株式会社 山田文具 渋谷店.
    assert score("03_misread_date.heic", "vendor")["correct"]
    assert_equal [ "other", "books", false, nil, false ], score("03_misread_date.heic", "category").values_at("expected", "actual", "correct", "check", "flagged")
    assert_equal [ "transportation", true ], score("04_two_receipts.jpg", "category", receipt: 1).values_at("expected", "correct")
  end

  test "a repeated file name is the next receipt in that file" do
    assert_equal [ 1188, 2300 ], [ 0, 1 ].map { |index| score("04_two_receipts.jpg", "total", receipt: index)["actual"] }
    assert_equal [ 540, 648 ], %w[amount_10 amount_8].map { |field| score("04_two_receipts.jpg", field)["actual"] }
  end

  test "\"-\" means the field must be empty; a blank cell isn't scored" do
    empty = score("04_two_receipts.jpg", "registration_number")
    assert_equal [ nil, nil, true ], empty.values_at("expected", "actual", "correct")

    assert score("01_clean.jpg", "amount_8")["correct"] # no 8% line, as labelled
    assert_nil score("02_misread_total.jpg", "registration_number")
  end

  test "a value where the label says empty is a miss" do
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(@dir, "01_clean.jpg"), dir)
      File.write(File.join(dir, "ground_truth.csv"), "file,registration_number\n01_clean.jpg,-\n")
      run = Evaluation.new(dir: dir, provider: FakeProvider.new(response), today: Date.new(2026, 12, 13)).run

      score = run["files"].sole["scores"].sole
      assert_equal [ nil, "T1234567890123", false, false ], score.values_at("expected", "actual", "correct", "flagged")
      assert_equal 1, run["summary"]["unflagged_errors"].size
    end
  end

  test "a labelled file that gave no receipt misses every label, visibly" do
    scores = @run["files"].last["scores"]

    assert_equal %w[date total], scores.map { |score| score["field"] }
    assert_equal [ [ false, "no_receipt", true ] ], scores.map { |score| score.values_at("correct", "check", "flagged") }.uniq
    assert_match "too_small", scores.first["note"]
  end

  test "tokens and time are totalled, and each file keeps its raw response" do
    assert_equal [ 15_400, 2_080 ], @summary.values_at("input_tokens", "output_tokens")
    assert_kind_of Integer, @summary["duration_ms"]
    assert_equal "msg_test", @run["files"].first["raw_response"]["id"]
    assert_nil @run["files"].last["raw_response"]
  end

  test "the run survives a round trip through JSON, so it can be saved and replayed" do
    saved = JSON.parse(JSON.generate(@run))
    again = Evaluation.new(dir: @dir, provider: ReceiptExtraction::ReplayProvider.new(saved), today: Date.new(2026, 12, 13)).run

    assert_equal saved["summary"].except("duration_ms"), JSON.parse(JSON.generate(again))["summary"].except("duration_ms")
  end

  test "the report leads with the unflagged errors" do
    report = ReceiptExtraction::EvaluationReport.new(@run).to_s

    assert_match(/UNFLAGGED ERRORS \(2\).*\n\s+02_misread_total\.jpg\s+amount_10\s+expected 3520, got 3250\n\s+03_misread_date\.heic\s+date\s+expected 2026-11-03, got 2026-11-08/, report)
    assert_operator report.index("UNFLAGGED ERRORS"), :<, report.index("Accuracy per field")
    assert_match "Wrong fields that stage 3 flagged: 4/6 (66%)", report
    assert_match "Correct fields flagged suspect (false alarms): 1/19 (5%)", report
    assert_match(/registration_number\s+2\/3 \(66%\)/, report)
    assert_match "rejected: 06_thumbnail.png (too_small", report
    assert_match "Not in ground_truth.csv, so not scored: 05_flyer.jpg", report
    # 15,400 × $4 + 2,080 × $20 per million = $0.0616 + $0.0416
    assert_match "15400 input + 2080 output tokens, about $0.103", report
  end

  test "comparing two runs shows what changed" do
    better = JSON.parse(JSON.generate(@run))
    better["model"] = "claude-haiku-5-5"
    fixed = better["files"][2]["scores"].find { |score| score["field"] == "date" }
    fixed.merge!("actual" => "2026-11-03", "correct" => true)
    better["summary"] = Evaluation.summarize(better)

    comparison = ReceiptExtraction::EvaluationReport.compare(@run, better)

    assert_match(/date\s+4\/6 \(66%\)\s+5\/6 \(83%\)/, comparison)
    assert_match(/unflagged errors\s+2\s+1/, comparison)
    assert_match "Outcome changed (1):", comparison
    assert_match(/03_misread_date\.heic\s+date\s+expected 2026-11-03 \| A MISS 2026-11-08 \| B ok 2026-11-03/, comparison)
  end

  test "ground truth is checked before anything is sent" do
    provider = FakeProvider.new

    error = with_ground_truth("file,date,total,category,colour\n01_clean.jpg,3 Dec,12.5,おやつ,red\n,2026-12-03,,,\n") do |dir|
      assert_raises(Evaluation::InvalidGroundTruth) { Evaluation.new(dir: dir, provider: provider).run }
    end
    assert_match "unknown columns: colour", error.message
    assert_match "line 2: date isn't a date (YYYY-MM-DD): 3 Dec", error.message
    assert_match "line 2: total isn't a whole number of yen: 12.5", error.message
    assert_match "line 2: category isn't a category: おやつ", error.message
    assert_match "line 3: no file name", error.message

    error = with_ground_truth("file,total\nmissing.jpg,100\n") do |dir|
      assert_raises(Evaluation::InvalidGroundTruth) { Evaluation.new(dir: dir, provider: provider).run }
    end
    assert_match "missing.jpg", error.message

    error = assert_raises(Evaluation::InvalidGroundTruth) { Evaluation.new(dir: Dir.tmpdir, provider: provider).run }
    assert_match "ground_truth.csv not found", error.message
    assert_empty provider.inputs
  end

  test "the committed example ground truth is valid" do
    truth = Evaluation.load_ground_truth(Rails.root.join("eval/receipts/ground_truth.example.csv").to_s)

    assert_equal 4, truth.size
    assert_equal [ 12_800, 980 ], truth["two-on-one-page.pdf"].map { |row| row["total"] }
    assert_equal({ "registration_number" => nil, "category" => "transportation" }, truth["taxi.jpg"].sole.slice("registration_number", "category"))
  end

  private

  def score(file, field, receipt: 0)
    @run["files"].find { |entry| entry["file"] == file }["scores"]
      .find { |score| score["field"] == field && score["receipt"] == receipt }
  end

  def with_ground_truth(csv)
    Dir.mktmpdir do |dir|
      FileUtils.cp(File.join(@dir, "01_clean.jpg"), dir)
      File.write(File.join(dir, "ground_truth.csv"), csv)
      yield dir
    end
  end
end
