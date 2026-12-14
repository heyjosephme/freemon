# frozen_string_literal: true

# Reads a photo or PDF of a 領収書 into structured data for an Expense, in
# three stages: Normalizer (make the file sendable), a provider (one model
# call with a strict output schema) and Checker (deterministic rules that mark
# each field ok, suspect or missing). Pipeline runs them; `scan!` also keeps
# the result as a ReceiptScan.
#
# This is the app's only call to an outside service, so it is opt-in: nothing
# is sent unless FREEMON_ANTHROPIC_API_KEY is set, and never in the demo. The
# variable is the app's own on purpose. A key exported for other tools
# (ANTHROPIC_API_KEY) or a stored `ant auth login` session doesn't switch it on.
module ReceiptExtraction
  API_KEY_ENV = "FREEMON_ANTHROPIC_API_KEY"
  MODEL_ENV = "RECEIPT_EXTRACTION_MODEL"
  EFFORT_ENV = "RECEIPT_EXTRACTION_EFFORT"
  DEFAULT_MODEL = "claude-opus-5-5"
  DEFAULT_EFFORT = "medium"

  class Disabled < StandardError; end
  # The provider couldn't be reached or refused the request.
  class ProviderError < StandardError; end

  # What a provider hands back: the response exactly as received (`raw`, kept
  # for later evaluation) and the few values the pipeline reads from it.
  Response = Data.define(:raw, :text, :model, :stop_reason, :input_tokens, :output_tokens) do
    # From a Messages API response as a Hash, live or replayed from a saved run.
    def self.from_message(message)
      text = Array(message["content"]).select { |block| block["type"] == "text" }.map { |block| block["text"] }.join
      usage = message["usage"] || {}
      new(raw: message, text: text, model: message["model"], stop_reason: message["stop_reason"],
          input_tokens: usage["input_tokens"], output_tokens: usage["output_tokens"])
    end
  end

  module_function

  def api_key = ENV[API_KEY_ENV].presence

  def enabled? = api_key.present? && !Freemon::Demo.enabled?

  def model = ENV[MODEL_ENV].presence || DEFAULT_MODEL

  def effort = ENV[EFFORT_ENV].presence || DEFAULT_EFFORT

  def provider(model: self.model, effort: self.effort)
    raise Disabled, "領収書の読み取りは無効です（#{API_KEY_ENV} が未設定、またはデモモード）" unless enabled?

    AnthropicProvider.new(api_key: api_key, model: model, effort: effort)
  end

  # Runs a file through the pipeline and keeps everything in the book: the
  # original, the raw response and the checks. Rejected and failed scans are
  # kept too.
  def scan!(bytes, filename:, book:, provider: self.provider)
    scan = Pipeline.new(provider: provider, book: book).call(bytes, filename: filename)
    scan.original.attach(io: StringIO.new(bytes), filename: filename, content_type: scan.content_type)
    scan.save!
    scan
  end
end
