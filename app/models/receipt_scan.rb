# frozen_string_literal: true

# A file that went through ReceiptExtraction::Pipeline: the original, what the
# model answered and what it cost. Each receipt found in it is a ReceiptScanItem.
class ReceiptScan < ApplicationRecord
  belongs_to :book
  has_many :items, -> { order(:position) }, class_name: "ReceiptScanItem", dependent: :destroy, inverse_of: :receipt_scan
  has_one_attached :original

  # rejected: stage 1 turned the file away, so no model call was made.
  # failed:   the call was made (or attempted) and gave nothing usable.
  enum :status, { extracted: 0, rejected: 1, failed: 2 }

  validates :original_filename, :byte_size, :sha256, presence: true
end
