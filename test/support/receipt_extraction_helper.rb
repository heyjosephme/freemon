# frozen_string_literal: true

# Stand-ins for the model in receipt-extraction tests. Nothing here touches
# the network.
module ReceiptExtractionHelper
  # Answers with whatever it was given, in order, and remembers what it was sent.
  class FakeProvider
    attr_reader :inputs, :model, :effort

    def initialize(*responses, model: "fake-model", effort: "medium")
      @responses = responses
      @inputs = []
      @model = model
      @effort = effort
    end

    def name = "fake"

    def extract(input, prompt:, schema:)
      @inputs << input
      response = @responses.shift or raise "FakeProvider has no response left"
      raise response if response.is_a?(Exception)

      response
    end
  end

  # A clean single-rate receipt as the model would return it; override any field.
  def receipt(**overrides)
    {
      "date_text" => "2026年12月3日", "date" => "2026-12-03",
      "vendor_name" => "テスト商店", "registration_number" => "T1234567890123",
      "total_text" => "¥3,520", "total" => 3520,
      "tax_lines" => [ { "rate" => "10", "amount" => 3520, "tax" => 320 } ],
      "payment_method" => "cash", "description" => "文房具",
      "suggestion" => { "category" => "other", "reason" => "事務用品のため" }
    }.merge(overrides.stringify_keys)
  end

  # A Messages API response body carrying `output` as its JSON text.
  def api_message(output, stop_reason: "end_turn", input_tokens: 3000, output_tokens: 400)
    text = output.is_a?(String) ? output : output.to_json
    { "id" => "msg_test", "type" => "message", "role" => "assistant", "model" => "fake-model",
      "content" => [ { "type" => "text", "text" => text } ], "stop_reason" => stop_reason,
      "usage" => { "input_tokens" => input_tokens, "output_tokens" => output_tokens } }
  end

  def response(image_type: "receipt", receipts: [ receipt ], **options)
    ReceiptExtraction::Response.from_message(api_message({ "image_type" => image_type, "receipts" => receipts }, **options))
  end
end
