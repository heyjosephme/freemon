# frozen_string_literal: true

module ReceiptExtraction
  # The one real provider: a single Messages API call with the file, the prompt
  # and a strict JSON schema. Anything else that answers `name`, `model`,
  # `effort` and `extract(input, prompt:, schema:)` with a Response can stand
  # in for it; the tests and ReplayProvider do.
  class AnthropicProvider
    # Room for the model's thinking as well as the JSON; a receipt's answer is
    # a few hundred tokens.
    MAX_TOKENS = 16_000
    TIMEOUT = 180 # seconds

    attr_reader :model, :effort

    # The key is always passed in, so the SDK never falls back to
    # ANTHROPIC_API_KEY or a profile on disk.
    def initialize(api_key:, model:, effort:, client: nil)
      @model = model
      @effort = effort
      @client = client || begin
        require "anthropic"
        Anthropic::Client.new(api_key: api_key, timeout: TIMEOUT)
      end
    end

    def name = "anthropic"

    def extract(input, prompt:, schema:)
      message = @client.messages.create(
        model: model,
        max_tokens: MAX_TOKENS,
        system_: prompt,
        messages: [ { role: "user", content: [ file_block(input), { type: "text", text: Schema::USER_TEXT } ] } ],
        output_config: { effort: effort, format: { type: :json_schema, schema: schema } }
      )
      Response.from_message(JSON.parse(message.to_json))
    rescue Anthropic::Errors::AuthenticationError, Anthropic::Errors::PermissionDeniedError => e
      raise ProviderError, "APIキーが拒否されました（#{API_KEY_ENV} を確認してください）: #{e.message}"
    rescue Anthropic::Errors::RateLimitError => e
      raise ProviderError, "レート制限に達しました: #{e.message}"
    rescue Anthropic::Errors::APIStatusError => e
      raise ProviderError, "APIエラー (#{e.status}): #{e.message}"
    rescue Anthropic::Errors::APIConnectionError => e
      raise ProviderError, "APIに接続できません: #{e.message}"
    end

    private

    def file_block(input)
      { type: input.kind == :pdf ? "document" : "image",
        source: { type: "base64", media_type: input.media_type, data: Base64.strict_encode64(input.data) } }
    end
  end
end
