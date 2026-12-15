# frozen_string_literal: true

# 現金を管理する: the book's switch for cash, on 事業者情報. Off (where every
# book starts), 現金 isn't offered as 支払元 or as where a sale was received;
# on, it is, and 期首残高 lists it. Its own form, so it saves by itself.
class Components::CashSetting < Components::Base
  def initialize(managed:)
    @managed = managed
  end

  def view_template
    render Card.new(title: t(".title")) do
      form_with(url: cash_business_profile_path, method: :patch, id: "cash-setting", class: "space-y-3") do
        div(class: "flex items-start gap-2") do
          input(type: "hidden", name: "book[cash_managed]", value: "0")
          input(type: "checkbox", id: "book_cash_managed", name: "book[cash_managed]", value: "1", checked: @managed, class: "mt-0.5 #{CHECKBOX}")
          label(for: "book_cash_managed", class: "text-sm") do
            span(class: "block font-medium text-ink") { t(".label") }
            span(class: "block text-muted") { t(".hint") }
          end
        end
        button(type: "submit", class: Button.classes(variant: :secondary, size: :sm)) { t(".save") }
      end
    end
  end
end
