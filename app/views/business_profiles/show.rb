# frozen_string_literal: true

# 事業者情報: the book's settings. Who it is kept for, their インボイス
# registration, and the addresses and bank accounts that 請求書 and 領収書
# choose from, each list with its default first.
class Views::BusinessProfiles::Show < Views::Base
  ROW_LINK = "text-sm whitespace-nowrap cursor-pointer"

  def initialize(business_profile:, addresses:, bank_accounts:, cash_managed: false)
    @business_profile = business_profile
    @cash_managed = cash_managed
    @addresses = addresses
    @bank_accounts = bank_accounts
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: root_path) do
      render Button.new(href: edit_business_profile_path, size: :sm) { t("common.edit") }
    end

    div(class: "max-w-2xl space-y-6") do
      render Card.new(title: t(".issuer")) do
        dl(class: "grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2") do
          detail term(:trade_name), @business_profile.trade_name
          detail t(".name"), @business_profile.name
          detail t(".phone"), @business_profile.phone
          detail t(".email"), @business_profile.email
        end
      end

      render Card.new(title: t(".invoice_registration")) do
        dl(id: "invoice-registration", class: "grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2") do
          detail t(".registration_number"), @business_profile.registration_number
          detail term(:invoice_registration_date), @business_profile.registered_on && l(@business_profile.registered_on, format: :full)
        end
        unless @business_profile.registration_number
          p(class: "mt-4 text-sm text-muted") { t(".no_registration_number") }
        end
      end

      render Card.new(title: t(".addresses")) do
        choices("addresses", @addresses, hint: t(".addresses_hint"), none: t(".no_addresses"),
                add: [ t(".add_address"), new_business_address_path ]) do |address|
          row(address, title: address.label, text: [ address.postal_code.presence && "〒#{address.postal_code}", address.address ].compact_blank.join(" "),
              edit: edit_business_address_path(address), default: make_default_business_address_path(address),
              delete: business_address_path(address), confirm: t(".delete_address_confirm", name: address.display_name))
        end
      end

      render Card.new(title: t(".bank_accounts")) do
        choices("bank-accounts", @bank_accounts, hint: t(".bank_accounts_hint"), none: t(".no_bank_accounts"),
                add: [ t(".add_bank_account"), new_bank_account_path ]) do |account|
          row(account, title: account.label, text: [ account.summary, account.holder ].compact_blank.join(" / "),
              edit: edit_bank_account_path(account), default: make_default_bank_account_path(account),
              delete: bank_account_path(account), confirm: t(".delete_bank_account_confirm", name: account.display_name))
        end
      end

      render CashSetting.new(managed: @cash_managed)
    end
  end

  private

  def detail(label, value)
    div do
      dt(class: "text-xs text-muted") { label }
      dd(class: "text-ink") { value.presence || "—" }
    end
  end

  def choices(id, records, hint:, none:, add:, &item)
    p(class: "mb-4 text-sm text-muted") { records.empty? ? none : hint }
    ul(id: id, class: "divide-y divide-line") { records.each(&item) } if records.any?
    div(class: "pt-4") { a(href: add.last, class: "#{LINK} text-sm") { add.first } }
  end

  # One address or bank account: what it is, whether it is the default, and
  # what can be done with it.
  def row(record, title:, text:, edit:, default:, delete:, confirm:)
    li(class: "flex flex-wrap items-center justify-between gap-x-6 gap-y-2 py-3") do
      div(class: "min-w-0 text-sm") do
        div(class: "flex items-center gap-2") do
          span(class: "font-medium text-ink") { title } if title
          render Badge.new(text: t(".default"), color: :indigo) if record.is_default?
        end
        div(class: title ? "text-muted" : "text-ink") { text }
      end
      div(class: "flex items-center gap-3") do
        button_to t(".make_default"), default, class: "#{LINK} #{ROW_LINK}" unless record.is_default?
        a(href: edit, class: "#{LINK} #{ROW_LINK}") { t("common.edit") }
        button_to t("common.delete"), delete, method: :delete, class: "text-negative hover:underline underline-offset-4 #{ROW_LINK}",
          data: { turbo_confirm: confirm }
      end
    end
  end
end
