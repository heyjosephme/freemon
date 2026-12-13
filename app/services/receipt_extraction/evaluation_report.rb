# frozen_string_literal: true

module ReceiptExtraction
  # Prints a saved eval run (or two of them side by side) for the terminal.
  class EvaluationReport
    # USD per million tokens (input, output): list prices as of 2026-11, only
    # for the cost estimate. A model that isn't here gets token counts alone.
    PRICES = {
      "claude-fable-5-2" => [ 8.0, 40.0 ],
      "claude-opus-5-5" => [ 4.0, 20.0 ],
      "claude-sonnet-5-5" => [ 2.0, 10.0 ],
      "claude-haiku-5-5" => [ 0.10, 0.50 ]
    }.freeze

    def initialize(run)
      @run = run
      @summary = run["summary"]
    end

    def to_s
      [ header, unflagged, flagging, accuracy, misses, costs ].flatten.compact.join("\n")
    end

    # Two runs over the same folder: accuracy per field, the flagging numbers,
    # cost, and every field whose outcome changed.
    def self.compare(a, b)
      names = [ a, b ].map { |run| "#{run["model"]} (#{run["effort"]}, #{run["started_at"]})" }
      lines = [ "A: #{names[0]}", "B: #{names[1]}", "", format("%-22s %12s %12s", "", "A", "B") ]
      Evaluation::FIELDS.each do |field|
        cells = [ a, b ].map { |run| ratio(*run.dig("summary", "fields", field).values_at("correct", "labelled")) }
        lines << format("%-22s %12s %12s", field, *cells)
      end
      rows = {
        "errors flagged" => ->(s) { ratio(s["wrong_flagged"], s["wrong"]) },
        "unflagged errors" => ->(s) { s["unflagged_errors"].size.to_s },
        "false alarms" => ->(s) { ratio(s["false_alarms"], s["correct"]) },
        "tokens in / out" => ->(s) { "#{s["input_tokens"]}/#{s["output_tokens"]}" },
        "seconds" => ->(s) { (s["duration_ms"] / 1000.0).round(1).to_s }
      }
      rows.each { |label, value| lines << format("%-22s %12s %12s", label, value.(a["summary"]), value.(b["summary"])) }
      lines << format("%-22s %12s %12s", "est. cost (USD)", *[ a, b ].map { |run| new(run).cost&.then { |usd| format("$%.3f", usd) } || "?" })

      outcomes = [ a, b ].map do |run|
        run["files"].flat_map { |file| file["scores"].map { |score| [ [ file["file"], score["receipt"], score["field"] ], score ] } }.to_h
      end
      changed = (outcomes[0].keys & outcomes[1].keys).select { |key| outcomes[0][key]["correct"] != outcomes[1][key]["correct"] }
      lines << "" << "Outcome changed (#{changed.size}):"
      changed.each do |key|
        was, now = outcomes.map { |scores| scores[key] }
        lines << format("  %-28s %-20s expected %s | A %s %s | B %s %s", key[0], key[2], show(was["expected"]),
                        mark(was), show(was["actual"]), mark(now), show(now["actual"]))
      end
      lines.join("\n")
    end

    def self.ratio(part, whole) = whole.to_i.zero? ? "-" : format("%d/%d (%d%%)", part, whole, 100 * part / whole)
    def self.show(value) = value.nil? ? "(empty)" : value.to_s
    def self.mark(score) = score["correct"] ? "ok" : "MISS"

    def cost
      input, output = PRICES[@run["model"]]
      (@summary["input_tokens"] * input + @summary["output_tokens"] * output) / 1_000_000.0 if input
    end

    private

    def header
      statuses = @summary["statuses"].map { |status, count| "#{count} #{status}" }.join(", ")
      lines = [ "Receipt extraction eval: #{@run["model"]} (effort #{@run["effort"]}, prompt #{@run["prompt_version"]})",
                "#{@run["dir"]}: #{@summary["files"]} files (#{statuses})" ]
      unlabelled = @summary["unlabelled_files"]
      lines << "Not in #{Evaluation::GROUND_TRUTH}, so not scored: #{unlabelled.join(", ")}" if unlabelled.any?
      @run["files"].select { |file| file["status"] != "extracted" }.each do |file|
        lines << "  #{file["status"]}: #{file["file"]} (#{file["failure_reason"]})"
      end
      lines << ""
    end

    def unflagged
      errors = @summary["unflagged_errors"]
      return [ "UNFLAGGED ERRORS: none", "" ] if errors.empty?

      [ "UNFLAGGED ERRORS (#{errors.size}): wrong, and stage 3 said ok",
        *errors.map { |score| miss_line(score) }, "" ]
    end

    def flagging
      [ "Wrong fields that stage 3 flagged: #{self.class.ratio(@summary["wrong_flagged"], @summary["wrong"])}",
        "Correct fields flagged suspect (false alarms): #{self.class.ratio(@summary["false_alarms"], @summary["correct"])}",
        "" ]
    end

    def accuracy
      [ "Accuracy per field (correct / labelled):",
        *@summary["fields"].map { |field, counts| format("  %-22s %s", field, self.class.ratio(counts["correct"], counts["labelled"])) },
        "  (category is the model's suggestion; stage 3 has no rule for it)", "" ]
    end

    def misses
      all = @summary["misses"]
      return if all.empty?

      [ "All misses (#{all.size}):", *all.map { |score| miss_line(score, flag: true) }, "" ]
    end

    def miss_line(score, flag: false)
      line = format("  %-28s %-20s expected %s, got %s", score["file"], score["field"],
                    self.class.show(score["expected"]), self.class.show(score["actual"]))
      line += "  [#{score["check"] || "no rule"}#{": #{score["note"]}" if score["note"]}]" if flag
      line
    end

    def costs
      lines = [ "Per file:" ]
      @run["files"].each do |file|
        lines << format("  %-28s %6.1fs  %6d in  %6d out", file["file"], file["duration_ms"].to_i / 1000.0,
                        file["input_tokens"].to_i, file["output_tokens"].to_i)
      end
      total = format("Total: %.1fs, %d input + %d output tokens", @summary["duration_ms"] / 1000.0,
                     @summary["input_tokens"], @summary["output_tokens"])
      total += format(", about $%.3f at list prices ($%.4f a file)", cost, cost / [ @summary["files"], 1 ].max) if cost
      lines << total
    end
  end
end
