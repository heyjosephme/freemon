# frozen_string_literal: true

# 取引先: who a 請求書 or 領収書 is addressed to. Revenues keep their own
# free-text client_name and don't refer to these.
class Client < ApplicationRecord
  # 敬称 as it is printed after the name on a document, which is always
  # Japanese; and each one's term in the glossary, for the form that chooses it.
  PRINTED_HONORIFICS = { "onchu" => "御中", "sama" => "様" }.freeze
  HONORIFIC_TERMS = { "onchu" => :honorific_organisation, "sama" => :honorific_person }.freeze

  belongs_to :book
  has_many :documents, dependent: :restrict_with_error

  enum :honorific, { onchu: 0, sama: 1 }, default: :onchu

  # 支払条件: optional. With it, a new 請求書's 支払期限 follows its issue date.
  enum :payment_terms, { end_of_month: 0, end_of_next_month: 1, end_of_month_after_next: 2, net_30: 3 }, prefix: :due

  validates :name, presence: true

  scope :ordered, -> { order(:name, :id) }

  def printed_honorific = PRINTED_HONORIFICS[honorific]

  # [[label, value], …] for the form: "御中", or "For an organisation (御中)".
  def self.honorific_choices = HONORIFIC_TERMS.map { |honorific, term| [ Freemon::Glossary.term(term), honorific ] }

  def payment_terms_label = self.class.enum_label(:payment_terms, payment_terms)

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
