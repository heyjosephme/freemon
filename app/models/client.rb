# frozen_string_literal: true

# 取引先: who a 請求書 or 領収書 is addressed to. Revenues keep their own
# free-text client_name and don't refer to these.
class Client < ApplicationRecord
  HONORIFIC_LABELS = { "onchu" => "御中", "sama" => "様" }.freeze

  PAYMENT_TERMS_LABELS = {
    "end_of_month" => "当月末", "end_of_next_month" => "翌月末",
    "end_of_month_after_next" => "翌々月末", "net_30" => "発行日から30日"
  }.freeze

  belongs_to :book
  has_many :documents, dependent: :restrict_with_error

  enum :honorific, { onchu: 0, sama: 1 }, default: :onchu

  # 支払条件: optional. With it, a new 請求書's 支払期限 follows its issue date.
  enum :payment_terms, { end_of_month: 0, end_of_next_month: 1, end_of_month_after_next: 2, net_30: 3 }, prefix: :due

  validates :name, presence: { message: "入力してください" }

  scope :ordered, -> { order(:name, :id) }

  def honorific_label = HONORIFIC_LABELS[honorific]

  def payment_terms_label = PAYMENT_TERMS_LABELS[payment_terms]

  # 支払期限 for a 請求書 issued on that date; nil without 支払条件.
  # document_form_controller.js repeats these rules in the browser.
  def due_date_for(issued_on)
    case payment_terms
    when "end_of_month" then issued_on.end_of_month
    when "end_of_next_month" then (issued_on >> 1).end_of_month
    when "end_of_month_after_next" then (issued_on >> 2).end_of_month
    when "net_30" then issued_on + 30
    end
  end
end
