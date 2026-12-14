# frozen_string_literal: true

namespace :receipts do
  desc "Run a folder of receipts through extraction and score it against ground_truth.csv. " \
       "Usage: bin/rails receipts:eval [DIR=eval/receipts] [MODEL=claude-opus-5-5] [EFFORT=medium] [REPLAY=eval/runs/x.json] [OUT=eval/runs]"
  task eval: :environment do
    $stdout.sync = true
    dir = ENV["DIR"].presence || "eval/receipts"
    abort "フォルダが見つかりません: #{dir}" unless File.directory?(dir)

    provider =
      if (replay = ENV["REPLAY"].presence)
        abort "ファイルが見つかりません: #{replay}" unless File.file?(replay)
        ReceiptExtraction::ReplayProvider.new(JSON.parse(File.read(replay)))
      elsif ReceiptExtraction.enabled?
        ReceiptExtraction.provider(model: ENV["MODEL"].presence || ReceiptExtraction.model,
                                   effort: ENV["EFFORT"].presence || ReceiptExtraction.effort)
      else
        abort "領収書の読み取りは無効です。#{ReceiptExtraction::API_KEY_ENV} を設定してください（デモモードでは使えません）。"
      end

    begin
      run = ReceiptExtraction::Evaluation.new(dir: dir, provider: provider, progress: ->(line) { puts line }).run
    rescue ReceiptExtraction::Evaluation::InvalidGroundTruth => e
      abort e.message
    end

    out = ENV["OUT"].presence || "eval/runs"
    FileUtils.mkdir_p(out)
    name = "#{Time.current.strftime("%Y%m%d-%H%M%S")}-#{provider.model.to_s.gsub(/[^\w.\-]/, "_")}#{"-replay" if replay}.json"
    path = File.join(out, name)
    File.write(path, JSON.pretty_generate(run))

    puts "", ReceiptExtraction::EvaluationReport.new(run), "", "Saved to #{path}"
  end

  desc "Compare two saved eval runs. Usage: bin/rails receipts:compare A=eval/runs/a.json B=eval/runs/b.json"
  task compare: :environment do
    runs = %w[A B].map do |key|
      path = ENV[key].presence or abort "使い方: bin/rails receipts:compare A=eval/runs/a.json B=eval/runs/b.json"
      abort "ファイルが見つかりません: #{path}" unless File.file?(path)
      JSON.parse(File.read(path))
    end
    puts ReceiptExtraction::EvaluationReport.compare(*runs)
  end
end
