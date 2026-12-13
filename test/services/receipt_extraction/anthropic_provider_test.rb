# frozen_string_literal: true

require "test_helper"
require "support/receipt_extraction_helper"
require "anthropic"

class ReceiptExtraction::AnthropicProviderTest < ActiveSupport::TestCase
  include ReceiptExtractionHelper

  # Stands where Anthropic::Client would: `client.messages.create(**params)`.
  class FakeClient
    attr_reader :params

    def initialize(result) = @result = result
    def messages = self

    def create(**params)
      @params = params
      raise @result if @result.is_a?(Exception)

      @result
    end
  end

  Input = ReceiptExtraction::Normalizer::Result

  setup do
    @image = Input.new(kind: :image, media_type: "image/jpeg", data: "\xFF\xD8jpeg".b, filename: "r.jpg",
                       content_type: "image/heic", width: 800, height: 1400, pages: nil)
    @reply = Anthropic::Models::Message.new(
      id: "msg_1", type: :message, role: :assistant, model: "claude-opus-5-5", stop_reason: :end_turn,
      content: [ { type: :thinking, thinking: "", signature: "sig" }, { type: :text, text: '{"image_type":"not_a_receipt","receipts":[]}' } ],
      usage: { input_tokens: 3210, output_tokens: 87 }
    )
  end

  test "sends one request: the image, the prompt, and the schema as a strict output format" do
    client = FakeClient.new(@reply)
    extract(client)

    params = client.params
    assert_equal [ "claude-opus-5-5", "the prompt" ], params.values_at(:model, :system_)
    assert_equal({ effort: "medium", format: { type: :json_schema, schema: { type: "object" } } }, params[:output_config])
    assert_not params.key?(:thinking)
    assert_not params.key?(:temperature)

    file, text = params[:messages].sole[:content]
    assert_equal({ type: "image", source: { type: "base64", media_type: "image/jpeg", data: Base64.strict_encode64(@image.data) } }, file)
    assert_equal "text", text[:type]
  end

  test "sends a PDF as a document" do
    client = FakeClient.new(@reply)
    extract(client, input: @image.with(kind: :pdf, media_type: "application/pdf", data: "%PDF-1.4"))

    assert_equal [ "document", "application/pdf" ], client.params[:messages].sole[:content].first.then { |block| [ block[:type], block[:source][:media_type] ] }
  end

  test "returns the text, usage and the whole response" do
    response = extract(FakeClient.new(@reply))

    assert_equal '{"image_type":"not_a_receipt","receipts":[]}', response.text
    assert_equal [ "claude-opus-5-5", "end_turn", 3210, 87 ], [ response.model, response.stop_reason, response.input_tokens, response.output_tokens ]
    assert_equal "msg_1", response.raw["id"]
    assert_equal %w[thinking text], response.raw["content"].map { |block| block["type"] }
  end

  test "API failures become ProviderError" do
    errors = {
      Anthropic::Errors::AuthenticationError => "APIキーが拒否されました",
      Anthropic::Errors::RateLimitError => "レート制限",
      Anthropic::Errors::BadRequestError => "APIエラー",
      Anthropic::Errors::APITimeoutError => "接続できません"
    }
    errors.each do |error_class, message|
      error = assert_raises(ReceiptExtraction::ProviderError) { extract(FakeClient.new(error_class.allocate)) }
      assert_match message, error.message
    end
  end

  private

  def extract(client, input: @image)
    ReceiptExtraction::AnthropicProvider.new(api_key: "sk-test", model: "claude-opus-5-5", effort: "medium", client: client)
      .extract(input, prompt: "the prompt", schema: { type: "object" })
  end
end
