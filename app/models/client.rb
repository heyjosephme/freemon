# frozen_string_literal: true

# 取引先: who a 請求書 or 領収書 is addressed to. Revenues keep their own
# free-text client_name and don't refer to these.
class Client < ApplicationRecord
  HONORIFIC_LABELS = { "onchu" => "御中", "sama" => "様" }.freeze

  has_many :documents, dependent: :restrict_with_error

  enum :honorific, { onchu: 0, sama: 1 }, default: :onchu

  validates :name, presence: { message: "入力してください" }

  scope :ordered, -> { order(:name, :id) }

  def honorific_label = HONORIFIC_LABELS[honorific]
end
