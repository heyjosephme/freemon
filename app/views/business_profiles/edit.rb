# frozen_string_literal: true

# 事業者情報: who the book is kept for. Their addresses and bank accounts are
# added from the page that shows these details.
class Views::BusinessProfiles::Edit < Views::Base
  def initialize(business_profile:, cash_managed: false)
    @business_profile = business_profile
    @cash_managed = cash_managed
  end

  def view_template
    saved = @business_profile.persisted?
    render PageHeader.new(title: t(".title"), back_path: saved ? business_profile_path : documents_path)

    form_with(model: @business_profile, url: business_profile_path, method: :patch, class: "max-w-2xl space-y-6") do |f|
      @business_profile.errors[:base].each { |error| p(class: "text-sm text-negative") { error } }

      render Card.new(title: t(".issuer")) do
        field(f, :trade_name, term(:trade_name), hint: t(".trade_name_hint"))
        field(f, :name, t(".name"))
        field(f, :phone, t(".phone"))
        field(f, :email, t(".email"), type: :email_field)
      end

      render Card.new(title: t(".invoice_registration")) do
        field(f, :registration_number, t(".registration_number"), placeholder: "T1234567890123",
          hint: t(".registration_number_hint"))
        field(f, :registered_on, term(:invoice_registration_date), type: :date_field, hint: t(".registered_on_hint"))

        p(class: "text-sm text-muted") { t(".addresses_note") } unless saved
        div(class: "flex items-center gap-4 pt-4") do
          f.submit(t("common.save"), class: Button.classes)
          a(href: business_profile_path, class: LINK) { t("common.cancel") } if saved
        end
      end
    end

    # The page that shows the saved details has this too; until there is one, it is here.
    div(class: "mt-6 max-w-2xl") { render CashSetting.new(managed: @cash_managed) } unless saved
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
