# frozen_string_literal: true

module ReceiptExtraction
  # Stage 1: turn whatever was uploaded into something the model accepts.
  # Photos are turned upright by their EXIF orientation, shrunk to the largest
  # size the model reads natively and saved as JPEG (so HEIC from an iPhone
  # works); EXIF, GPS position included, is dropped on the way. PDFs go as they
  # are, since the API reads them directly.
  #
  # It makes no judgement about quality. Only files that can't possibly work
  # are turned away; whether a photo is legible is the model's call.
  class Normalizer
    # Current Claude models read up to 2,576 px on the long edge; anything
    # larger is shrunk on their side anyway.
    MAX_EDGE = 2576
    MIN_EDGE = 600 # long edge; below this a receipt's small print is gone
    MAX_BYTES = 20.megabytes
    MAX_PDF_PAGES = 5
    JPEG_QUALITY = 90

    IMAGE_TYPES = %w[image/jpeg image/png image/webp image/heic image/heif].freeze
    PDF_TYPE = "application/pdf"

    # `code` is stable (tests and the eval report use it); the message is for
    # people, in the language being read when the file was turned away
    # (receipt_extraction.rejected.… in config/locales).
    class Rejected < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    # kind is :image (data is a JPEG) or :pdf. content_type is the original's.
    Result = Data.define(:kind, :media_type, :data, :filename, :content_type, :width, :height, :pages)

    def self.call(...) = new.call(...)

    def call(bytes, filename:)
      bytes = bytes.b
      reject!(:empty) if bytes.empty?
      if bytes.bytesize > MAX_BYTES
        reject!(:too_large, size: bytes.bytesize / 1.megabyte, limit: MAX_BYTES / 1.megabyte)
      end

      # By content, never by extension: a renamed file is still what it is.
      content_type = Marcel::MimeType.for(StringIO.new(bytes))
      if content_type == PDF_TYPE
        pdf(bytes, filename)
      elsif IMAGE_TYPES.include?(content_type)
        image(bytes, filename, content_type)
      else
        reject!(:unsupported_type, type: content_type)
      end
    end

    private

    def image(bytes, filename, content_type)
      require "vips"
      original = Vips::Image.new_from_buffer(bytes, "")
      long_edge = [ original.width, original.height ].max
      if long_edge < MIN_EDGE
        reject!(:too_small, width: original.width, height: original.height, minimum: MIN_EDGE)
      end

      # thumbnail applies the EXIF orientation; size: :down never enlarges;
      # fail_on: :error turns a truncated file into an error instead of grey rows.
      image = Vips::Image.thumbnail_buffer(bytes, MAX_EDGE, height: MAX_EDGE, size: :down, fail_on: :error)
      image = image.flatten(background: 255) if image.has_alpha?
      data = image.jpegsave_buffer(Q: JPEG_QUALITY, strip: true)
      Result.new(kind: :image, media_type: "image/jpeg", data: data, filename: filename, content_type: content_type,
                 width: image.width, height: image.height, pages: nil)
    rescue Vips::Error => e
      reject!(:unreadable, :unreadable_image, detail: e.message.lines.first.to_s.strip)
    end

    def pdf(bytes, filename)
      pages = PDF::Reader.new(StringIO.new(bytes)).page_count
      reject!(:too_many_pages, pages: pages, limit: MAX_PDF_PAGES) if pages > MAX_PDF_PAGES
      reject!(:unreadable, :no_pages) if pages.zero?

      Result.new(kind: :pdf, media_type: PDF_TYPE, data: bytes, filename: filename, content_type: PDF_TYPE,
                 width: nil, height: nil, pages: pages)
    rescue PDF::Reader::EncryptedPDFError
      reject!(:encrypted_pdf)
    rescue PDF::Reader::MalformedPDFError, PDF::Reader::UnsupportedFeatureError, PDF::Reader::InvalidPageError => e
      reject!(:unreadable, :unreadable_pdf, detail: e.message)
    end

    # `reason` names the message when one code has several.
    def reject!(code, reason = code, **details)
      raise Rejected.new(code, I18n.t("receipt_extraction.rejected.#{reason}", **details))
    end
  end
end
