# frozen_string_literal: true

class Views::FiscalYears::Index < Views::Base
  def initialize(fiscal_years:)
    @fiscal_years = fiscal_years
  end

  def view_template
    render PageHeader.new(title: t(".title")) do
      render Button.new(href: new_fiscal_year_path) { t(".new") }
    end

    if @fiscal_years.any?
      div(class: "grid gap-4") do
        @fiscal_years.each do |fy|
          render fiscal_year_card(fy)
        end
      end
    else
      render EmptyState.new(
        message: t(".empty"),
        action_text: t(".create_first"),
        action_path: new_fiscal_year_path
      )
    end
  end

  private

  def fiscal_year_card(fy)
    proc {
      a(href: fiscal_year_path(fy), class: "block") do
        render Card.new do
          div(class: "flex items-center justify-between") do
            div do
              h3(class: "font-display text-xl font-semibold text-ink mb-1") { t("common.year", year: fy.year) }
              div(class: "flex gap-2") do
                render Badge.new(text: fy.filing_type_label, color: fy.white? ? :gray : :indigo)
                render Badge.new(text: t(".this_year"), color: :green) if fy.year == FiscalYear.current_year
              end
            end
            div(class: "text-right text-sm tabular-nums text-muted") do
              p { t(".revenue", amount: yen(fy.total_revenue)) }
              p { t(".expenses", amount: yen(fy.total_expenses)) }
            end
          end
        end
      end
    }
  end
end
