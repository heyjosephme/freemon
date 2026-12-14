# frozen_string_literal: true

module ReceiptExtraction
  # Answers from a saved eval run instead of the network: each file gets the
  # raw response it got in that run. For re-scoring a run after changing the
  # stage 3 rules without paying for the model again, and for the tests.
  class ReplayProvider
    attr_reader :model, :effort

    def initialize(run)
      @model = run["model"]
      @effort = run["effort"]
      @responses = run.fetch("files").to_h { |file| [ file["file"], file["raw_response"] ] }
    end

    def name = "replay"

    def extract(input, prompt:, schema:)
      raw = @responses[input.filename] or raise ProviderError, "保存済みの実行結果に #{input.filename} の応答がありません"
      Response.from_message(raw)
    end
  end
end
