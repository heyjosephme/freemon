# frozen_string_literal: true

class Components::Disclaimer < Components::Base
  def view_template
    div(class: "bg-warning-soft border border-warning-line rounded-md p-4 mb-6") do
      p(class: "text-sm text-warning") do
        strong { t(".heading") }
        plain t(".body")
      end
    end
  end
end
