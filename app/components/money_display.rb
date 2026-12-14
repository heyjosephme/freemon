# frozen_string_literal: true

class Components::MoneyDisplay < Components::Base
  def initialize(amount:, size: :md)
    @amount = amount
    @size = size
  end

  def view_template
    classes = [
      "tabular-nums",
      size_classes,
      @amount.negative? ? "text-negative" : "text-ink"
    ].join(" ")

    span(class: classes) { yen(@amount) }
  end

  private

  def size_classes
    case @size
    when :sm then "text-sm"
    when :md then "text-base"
    when :lg then "text-xl font-semibold"
    end
  end
end
