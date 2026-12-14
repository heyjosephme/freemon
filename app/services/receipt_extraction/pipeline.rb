# frozen_string_literal: true

module ReceiptExtraction
  # Normalise, extract, check. Returns an unsaved ReceiptScan with its items
  # built, whatever happened: a file stage 1 turned away is `rejected`, a call
  # that gave nothing usable is `failed`, and both say why. Saving is the
  # caller's choice (ReceiptExtraction.scan! saves; the eval harness doesn't).
  class Pipeline
    # `book` is whose receipt it is: the scan belongs to it. Without one (the
    # eval harness) the scan can't be saved.
    def initialize(provider:, book: nil, today: Date.current, duplicates: true)
      @provider = provider
      @book = book
      @today = today
      @duplicates = duplicates
    end

    def call(bytes, filename:)
      scan = ReceiptScan.new(book: @book, original_filename: filename, byte_size: bytes.bytesize,
                             sha256: Digest::SHA256.hexdigest(bytes))
      input = normalize(scan, bytes, filename) or return scan
      response = extract(scan, input) or return scan
      build_items(scan, response)
      scan
    end

    private

    def normalize(scan, bytes, filename)
      input = Normalizer.call(bytes, filename: filename)
      scan.content_type = input.content_type
      input
    rescue Normalizer::Rejected => e
      scan.assign_attributes(status: :rejected, failure_reason: "#{e.code}: #{e.message}")
      nil
    end

    def extract(scan, input)
      scan.assign_attributes(provider: @provider.name, model: @provider.model, effort: @provider.effort,
                             prompt_version: Schema::PROMPT_VERSION)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      response = @provider.extract(input, prompt: Schema::PROMPT, schema: Schema::JSON_SCHEMA)
      scan.assign_attributes(raw_response: response.raw, model: response.model || @provider.model,
                             stop_reason: response.stop_reason,
                             input_tokens: response.input_tokens, output_tokens: response.output_tokens)
      response
    rescue ProviderError => e
      scan.assign_attributes(status: :failed, failure_reason: e.message)
      nil
    ensure
      scan.duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round if started
    end

    def build_items(scan, response)
      # A refusal or a cut-off answer isn't bound by the schema, so don't trust it.
      unless response.stop_reason == "end_turn"
        return scan.assign_attributes(status: :failed, failure_reason: I18n.t("receipt_extraction.failed.incomplete", stop_reason: response.stop_reason))
      end

      data = parse(response.text) or
        return scan.assign_attributes(status: :failed, failure_reason: I18n.t("receipt_extraction.failed.off_schema"))

      scan.assign_attributes(status: :extracted, image_type: data["image_type"])
      data["receipts"].each_with_index do |receipt, position|
        checks = Checker.call(receipt, book: @book, today: @today, duplicates: @duplicates)
        scan.items.build(position: position, extracted: receipt, checks: checks)
      end
    end

    # Strict output makes this shape all but certain; this is the backstop.
    def parse(text)
      data = JSON.parse(text)
      shape = data.is_a?(Hash) && Schema::IMAGE_TYPES.include?(data["image_type"]) &&
        data["receipts"].is_a?(Array) && data["receipts"].all?(Hash)
      data if shape
    rescue JSON::ParserError
      nil
    end
  end
end
