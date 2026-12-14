# frozen_string_literal: true

require "test_helper"
require "vips"

class ReceiptExtraction::NormalizerTest < ActiveSupport::TestCase
  Normalizer = ReceiptExtraction::Normalizer

  test "a JPEG comes back as a JPEG of the same size" do
    result = normalize(file_fixture("receipts/receipt.jpg").binread)

    assert_equal [ :image, "image/jpeg", "image/jpeg" ], [ result.kind, result.media_type, result.content_type ]
    assert_equal [ 800, 1407 ], [ result.width, result.height ]
    assert_equal [ 800, 1407 ], dimensions(result.data)
  end

  test "an iPhone HEIC photo is converted to JPEG" do
    result = normalize(file_fixture("receipts/receipt.heic").binread, filename: "IMG_0001.HEIC")

    assert_equal [ :image, "image/jpeg", "image/heic" ], [ result.kind, result.media_type, result.content_type ]
    assert_equal "jpegload_buffer", Vips::Image.new_from_buffer(result.data, "").get("vips-loader")
    assert_equal [ 800, 1407 ], dimensions(result.data)
  end

  test "a photo taken sideways is turned upright by its EXIF orientation, which is then dropped" do
    # Stored landscape (1200×800) with orientation 6: the camera was held upright.
    result = normalize(image(1200, 800, orientation: 6))

    assert_equal [ 800, 1200 ], dimensions(result.data)
    output = Vips::Image.new_from_buffer(result.data, "")
    assert_equal 0, output.get_typeof("orientation")
    assert_empty output.get_fields.grep(/exif/)
  end

  test "a large photo is shrunk to the model's native size, keeping its shape" do
    result = normalize(image(3000, 4000))

    assert_equal [ 1932, 2576 ], dimensions(result.data)
    assert_equal [ 1932, 2576 ], [ result.width, result.height ]
  end

  test "a small photo is never enlarged" do
    assert_equal [ 640, 480 ], dimensions(normalize(image(640, 480)).data)
  end

  test "a PNG with transparency is flattened onto white" do
    png = Vips::Image.black(700, 700, bands: 4).pngsave_buffer # fully transparent black
    output = Vips::Image.new_from_buffer(normalize(png).data, "")

    assert_equal 3, output.bands
    assert_operator output.avg, :>, 250
  end

  test "a PDF is passed through untouched, with its page count" do
    bytes = file_fixture("document.pdf").binread
    result = normalize(bytes, filename: "invoice.pdf")

    assert_equal [ :pdf, "application/pdf", 1 ], [ result.kind, result.media_type, result.pages ]
    assert_equal bytes, result.data
  end

  test "the type comes from the content, not the file name" do
    assert_equal :pdf, normalize(file_fixture("document.pdf").binread, filename: "photo.jpg").kind
    assert_equal :unsupported_type, rejection(file_fixture("expenses.csv").binread, filename: "receipt.jpg").code
  end

  test "rejects a file type the model can't read" do
    assert_equal :unsupported_type, rejection("GIF89a" + "\0" * 100).code
    assert_equal :unsupported_type, rejection("日付,内容,金額\n").code
  end

  test "rejects an empty file" do
    assert_equal :empty, rejection("").code
  end

  test "rejects a file over the size limit before opening it" do
    oversized = "\xFF\xD8\xFF".b + "\0".b * Normalizer::MAX_BYTES

    error = rejection(oversized)
    assert_equal :too_large, error.code
    assert_match "上限20MB", error.message
  end

  test "rejects an image too small to read" do
    error = rejection(image(599, 400))

    assert_equal :too_small, error.code
    assert_match "599×400px", error.message
    assert_equal :image, normalize(image(400, 600)).kind # the long edge decides
  end

  test "rejects a corrupt image" do
    truncated = file_fixture("receipts/receipt.jpg").binread[0, 200]

    # libvips writes its decoder warnings straight to stderr.
    capture_subprocess_io do
      assert_equal :unreadable, rejection(truncated).code
      assert_equal :unreadable, rejection("\x89PNG\r\n\x1A\n".b + "junk" * 50).code
    end
  end

  test "rejects a PDF with too many pages" do
    assert_equal 5, normalize(pdf(pages: 5)).pages

    error = rejection(pdf(pages: 6))
    assert_equal :too_many_pages, error.code
    assert_match "6ページ", error.message
  end

  test "rejects a password-protected PDF" do
    assert_equal :encrypted_pdf, rejection(pdf(password: "secret")).code
  end

  test "rejects a corrupt PDF" do
    assert_equal :unreadable, rejection("%PDF-1.4\nnot really a pdf").code
  end

  private

  def normalize(bytes, filename: "receipt") = Normalizer.call(bytes, filename: filename)

  def rejection(bytes, filename: "receipt")
    assert_raises(Normalizer::Rejected) { normalize(bytes, filename: filename) }
  end

  def dimensions(jpeg)
    image = Vips::Image.new_from_buffer(jpeg, "")
    [ image.width, image.height ]
  end

  def image(width, height, orientation: nil)
    image = Vips::Image.black(width, height, bands: 3).invert
    if orientation
      image = image.copy
      image.set_type(GObject::GINT_TYPE, "orientation", orientation)
    end
    image.jpegsave_buffer(Q: 60)
  end

  def pdf(pages: 1, password: nil)
    document = Prawn::Document.new
    (pages - 1).times { document.start_new_page }
    document.encrypt_document(user_password: password, owner_password: password) if password
    document.render
  end
end
