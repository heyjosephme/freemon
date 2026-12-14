# frozen_string_literal: true

class Deduction < ApplicationRecord
  belongs_to :fiscal_year

  enum :deduction_type, {
    kokumin_health: 0,   # 国民健康保険
    kokumin_pension: 1,  # 国民年金
    life_insurance: 2,   # 生命保険料控除
    medical: 3,          # 医療費控除
    furusato: 4,         # ふるさと納税（寄附金控除）
    other_deduction: 5   # その他の控除
  }

  validates :deduction_type, presence: true
  validates :amount, presence: true, numericality: { greater_than: 0, only_integer: true }

  def deduction_type_label = self.class.enum_label(:deduction_type, deduction_type)
end
