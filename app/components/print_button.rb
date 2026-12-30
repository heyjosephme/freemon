# frozen_string_literal: true

# 印刷: the browser's own print dialog (print_controller.js). Hidden until
# JavaScript shows it, and never on paper.
class Components::PrintButton < Components::Base
  def view_template
    button(type: "button", hidden: true, class: "#{Button.classes(variant: :secondary, size: :sm)} print:hidden",
           data: { controller: "print", action: "print#print" }) { t(".print") }
  end
end
