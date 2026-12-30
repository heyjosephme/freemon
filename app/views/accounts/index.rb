# frozen_string_literal: true

class Views::Accounts::Index < Views::Base
  def initialize(accounts:)
    @accounts = accounts
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: root_path) do
      render Button.new(href: new_account_path, size: :sm) { t(".add") }
    end

    Account.account_types.keys.each do |type|
      accounts_of_type = @accounts.select { |a| a.account_type == type }
      next if accounts_of_type.empty?

      div(class: "mb-6") do
        render Card.new(title: Account.account_type_label(type)) do
          table(class: "min-w-full divide-y divide-line") do
            thead do
              tr do
                th(class: th_classes) { t(".code") }
                th(class: th_classes) { t(".name") }
                th(class: th_classes) { t(".name_en") }
                th(class: th_classes) { "" }
              end
            end
            tbody(class: "divide-y divide-line") do
              accounts_of_type.each do |account|
                tr do
                  td(class: td_classes) { account.code }
                  td(class: "#{td_classes} font-medium") { account.name }
                  td(class: "#{td_classes} text-muted") { account.name_en || "" }
                  td(class: "#{td_classes} text-right") do
                    a(href: history_account_path(account), class: "#{LINK} text-sm whitespace-nowrap mr-3") { t(".history") }
                    a(href: edit_account_path(account), class: "#{LINK} text-sm whitespace-nowrap") { t("common.edit") }
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  private

  def th_classes
    "px-4 py-3 text-left text-xs font-medium text-muted uppercase tracking-wider"
  end

  def td_classes
    "px-4 py-3 text-sm tabular-nums text-ink"
  end
end
