# frozen_string_literal: true

# One line of a 請求書 or 領収書. The unit price is tax-exclusive or
# tax-inclusive as its document says.
class DocumentLine < ApplicationRecord
  # Percent per rate; 対象外 carries no consumption tax.
  RATES = { "standard" => 10, "reduced" => 8, "exempt" => nil }.freeze
  UNIT_SUGGESTIONS = %w[時間 日 式 個].freeze
  # What a copy of a line takes with it (a 領収書 from a 請求書, 複製).
  COPIED = %i[description quantity unit unit_price tax_rate].freeze

  belongs_to :document, inverse_of: :lines

  enum :tax_rate, { standard: 0, reduced: 1, exempt: 2 }, default: :standard

  validates :description, presence: true
  validates :quantity, numericality: { greater_than: 0, message: :not_positive }
  validates :unit_price, numericality: { only_integer: true, message: :not_whole_yen }

  normalizes :unit, with: ->(value) { value.strip.presence }

  before_save :ensure_document_unlocked
  before_destroy :ensure_document_unlocked

  # Whole yen, rounded down (1.5 × ¥333 = ¥499).
  def amount = (quantity.to_d * unit_price.to_i).floor

  def tax_rate_label = self.class.enum_label(:tax_rate, tax_rate)

  private

  # An issued document's content never changes.
  def ensure_document_unlocked
    raise ActiveRecord::ReadOnlyRecord, "発行済みの書類の明細は変更できません" if document.locked?
  end
end
