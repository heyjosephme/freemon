# frozen_string_literal: true

# 複製's inline row: the new-revenue form filled in from another revenue, loaded
# into the empty turbo-frame under that revenue. Saving reloads the whole page
# (_top), so the new revenue shows up in the list; キャンセル or Esc empties the
# frame again.
class Views::Revenues::CopyRow < Views::Base
  # The frame under each copyable revenue, which this row is rendered into.
  def self.frame_id(revenue) = "copy_revenue_#{revenue.id}"

  def initialize(fiscal_year:, revenue:, source:, return_to: nil)
    @fiscal_year = fiscal_year
    @revenue = revenue
    @source = source
    @return_to = return_to
  end

  def view_template
    turbo_frame(id: self.class.frame_id(@source), class: "block") do
      # The namespace keeps field ids apart when several rows are open at once.
      form_with(model: @revenue, url: fiscal_year_revenues_path(@fiscal_year), namespace: "copy_#{@source.id}",
                class: "my-1 flex flex-wrap items-center gap-2 rounded-md bg-primary-soft px-2 py-2",
                data: { turbo_frame: "_top", controller: "inline-form", action: "keydown.esc->inline-form#cancel" }) do |f|
        input(type: "hidden", name: "return_to", value: @return_to) if @return_to
        # Like any sale typed in by hand, the copy counts as received on its date, where the original was.
        f.hidden_field :marked_received, value: "1"
        f.hidden_field :deposit_account_id
        f.label :date, t("common.date"), class: "sr-only"
        f.date_field :date, required: true, class: "#{INPUT} w-36"
        f.label :client_name, t("common.client"), class: "sr-only"
        f.text_field :client_name, required: true, class: "#{INPUT} min-w-0 flex-1 basis-32"
        f.label :amount, t(".amount"), class: "sr-only"
        # Focused, so checking the amount and pressing Enter is all it takes.
        f.number_field :amount, required: true, min: 1, autofocus: true, class: "#{INPUT} w-28 text-right"
        # Only for a sale the client withholds from, where it changes with the amount.
        if @revenue.withholding_tax.to_i.positive?
          f.label :withholding_tax, term(:withholding), class: "text-xs text-muted"
          f.number_field :withholding_tax, min: 0, class: "#{INPUT} w-24 text-right"
        end
        f.submit t("common.register"), class: Button.classes(size: :sm)
        button(type: "button", data: { action: "inline-form#cancel" }, class: "text-xs text-muted hover:text-ink cursor-pointer") { t("common.cancel") }
      end
    end
  end
end
