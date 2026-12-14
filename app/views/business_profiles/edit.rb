# frozen_string_literal: true

# 事業者情報: the issuer printed on every 請求書 and 領収書.
class Views::BusinessProfiles::Edit < Views::Base
  def initialize(business_profile:)
    @business_profile = business_profile
  end

  def view_template
    saved = @business_profile.persisted?
    render PageHeader.new(title: t(".title"), back_path: saved ? business_profile_path : documents_path)

    form_with(model: @business_profile, url: business_profile_path, method: :patch, class: "max-w-2xl space-y-6") do |f|
      @business_profile.errors[:base].each { |error| p(class: "text-sm text-negative") { error } }

      render Card.new(title: t(".issuer")) do
        field(f, :trade_name, term(:trade_name), hint: t(".trade_name_hint"))
        field(f, :name, t(".name"))
        field(f, :postal_code, t(".postal_code"), placeholder: "150-0001")
        field(f, :address, t(".address"))
        field(f, :phone, t(".phone"))
        field(f, :email, t(".email"), type: :email_field)
        field(f, :registration_number, t(".registration_number"), placeholder: "T1234567890123",
          hint: t(".registration_number_hint"))
      end

      render Card.new(title: t(".bank_account")) do
        p(class: "mb-4 text-sm text-muted") { t(".bank_account_hint") }
        field(f, :bank_name, t(".bank_name"))
        field(f, :bank_branch, t(".bank_branch"))
        div(class: "mb-4") do
          f.label :bank_account_type, t(".bank_account_type"), class: LABEL
          f.select :bank_account_type, BusinessProfile.bank_account_type_choices, {}, class: "block w-full #{INPUT}"
        end
        field(f, :bank_account_number, t(".bank_account_number"))
        field(f, :bank_account_holder, t(".bank_account_holder"), placeholder: t(".bank_account_holder_example"))

        div(class: "flex items-center gap-4 pt-4") do
          f.submit(t("common.save"), class: Button.classes)
          a(href: business_profile_path, class: LINK) { t("common.cancel") } if saved
        end
      end
    end
  end

  private

  def field(f, attr, label, type: :text_field, hint: nil, **opts)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.send(type, attr, class: "block w-full #{INPUT}", **opts)
      p(class: "mt-1 text-sm text-muted") { hint } if hint
      @business_profile.errors[attr].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
    end
  end
end
