# frozen_string_literal: true

# A 請求書 / 領収書's status as a badge.
class Components::DocumentStatus < Components::Base
  COLORS = { "draft" => :yellow, "issued" => :green, "void" => :gray }.freeze

  def initialize(document:)
    @document = document
  end

  def view_template
    render Badge.new(text: @document.status_label, color: COLORS.fetch(@document.status))
  end
end
