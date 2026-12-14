# frozen_string_literal: true

require "test_helper"
require "rake"

# The eval task end to end on the committed fixture set, answered from
# responses.json (REPLAY), so nothing leaves the machine.
class ReceiptsTasksTest < ActiveSupport::TestCase
  VARIABLES = %w[DIR REPLAY OUT MODEL EFFORT A B].freeze

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("receipts:eval")
    Rake::Task["receipts:eval"].reenable
    Rake::Task["receipts:compare"].reenable
    @dir = file_fixture("receipt_eval").to_s
    @out = Dir.mktmpdir
    travel_to Time.zone.local(2026, 12, 13, 9, 30)
  end

  teardown do
    VARIABLES.each { |name| ENV.delete(name) }
    ENV.delete(ReceiptExtraction::API_KEY_ENV)
    FileUtils.rm_rf(@out)
  end

  test "scores the folder, prints the report and saves the run" do
    output = run_task("receipts:eval", DIR: @dir, REPLAY: File.join(@dir, "responses.json"), OUT: @out)

    assert_match "[6/6] 06_thumbnail.png", output
    assert_match "UNFLAGGED ERRORS (2)", output
    assert_match "Wrong fields that stage 3 flagged: 4/6 (66%)", output

    path = File.join(@out, "20261213-093000-claude-opus-5-5-replay.json")
    assert_match "Saved to #{path}", output
    saved = JSON.parse(File.read(path))
    assert_equal 6, saved["files"].size
    assert_equal 4, saved["summary"]["wrong_flagged"]
    assert_equal 3250, saved["files"][1]["receipts"][0]["extracted"]["total"]
  end

  test "writes nothing to the database" do
    assert_no_difference [ "ReceiptScan.count", "ActiveStorage::Blob.count" ] do
      run_task("receipts:eval", DIR: @dir, REPLAY: File.join(@dir, "responses.json"), OUT: @out)
    end
  end

  test "a saved run can be replayed and compared with itself" do
    run_task("receipts:eval", DIR: @dir, REPLAY: File.join(@dir, "responses.json"), OUT: @out)
    saved = Dir[File.join(@out, "*.json")].sole

    output = run_task("receipts:compare", A: saved, B: saved)

    assert_match(/errors flagged\s+4\/6 \(66%\)\s+4\/6 \(66%\)/, output)
    assert_match "Outcome changed (0):", output
  end

  test "refuses to run without the API key" do
    output = run_task("receipts:eval", DIR: @dir, OUT: @out, expect_exit: true)

    assert_match "FREEMON_ANTHROPIC_API_KEY を設定してください", output
    assert_empty Dir.children(@out)
  end

  test "refuses to run in the demo, key or not" do
    ENV[ReceiptExtraction::API_KEY_ENV] = "sk-test"
    Rails.configuration.x.demo = true

    assert_match "無効です", run_task("receipts:eval", DIR: @dir, OUT: @out, expect_exit: true)
  ensure
    Rails.configuration.x.demo = false
  end

  test "a bad ground-truth file stops the run before anything is sent" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "ground_truth.csv"), "file,total\nmissing.jpg,abc\n")
      output = run_task("receipts:eval", DIR: dir, REPLAY: File.join(@dir, "responses.json"), OUT: @out, expect_exit: true)

      assert_match "line 2: total isn't a whole number of yen: abc", output
    end
    assert_empty Dir.children(@out)
  end

  test "a missing folder or run file is reported" do
    assert_match "フォルダが見つかりません", run_task("receipts:eval", DIR: "no/such/folder", expect_exit: true)
    assert_match "使い方: bin/rails receipts:compare", run_task("receipts:compare", expect_exit: true)
  end

  private

  def run_task(name, expect_exit: false, **env)
    Rake::Task[name].reenable
    env.each { |key, value| ENV[key.to_s] = value }
    out, err = capture_io do
      if expect_exit
        error = assert_raises(SystemExit) { Rake::Task[name].invoke }
        assert_not error.success?
      else
        Rake::Task[name].invoke
      end
    end
    out + err
  end
end
