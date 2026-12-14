# frozen_string_literal: true

# 事業者情報: the saved issuer details, as they're printed on 請求書 and 領収書.
class Views::BusinessProfiles::Show < Views::Base
  def initialize(business_profile:)
    @business_profile = business_profile
  end

  def view_template
    render PageHeader.new(title: t(".title"), back_path: documents_path) do
      render Button.new(href: edit_business_profile_path, size: :sm) { t("common.edit") }
    end

    div(class: "max-w-2xl space-y-6") do
      render Card.new(title: t(".issuer")) do
        dl(class: "grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2") do
          detail term(:trade_name), @business_profile.trade_name
          detail t(".name"), @business_profile.name
          detail t(".postal_code"), @business_profile.postal_code.presence && "〒#{@business_profile.postal_code}"
          detail t(".address"), @business_profile.address
          detail t(".phone"), @business_profile.phone
          detail t(".email"), @business_profile.email
          detail t(".registration_number"), @business_profile.registration_number
        end
        unless @business_profile.registration_number
          p(class: "mt-4 text-sm text-muted") { t(".no_registration_number") }
        end
      end

      render Card.new(title: t(".bank_account")) do
        if @business_profile.bank_details?
          dl(class: "grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2") do
            detail t(".bank_name"), @business_profile.bank_name
            detail t(".bank_branch"), @business_profile.bank_branch
            detail t(".bank_account_type"), @business_profile.bank_account_type_label
            detail t(".bank_account_number"), @business_profile.bank_account_number
            detail t(".bank_account_holder"), @business_profile.bank_account_holder
          end
        else
          p(class: "text-sm text-muted") { t(".no_bank_account") }
        end
      end
    end
  end

  private

  def detail(label, value)
    div do
      dt(class: "text-xs text-muted") { label }
      dd(class: "text-ink") { value.presence || "—" }
    end
  end
end
