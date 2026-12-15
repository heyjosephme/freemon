# frozen_string_literal: true

# Adding or editing one of the book's addresses (事業者情報).
class Views::BusinessAddresses::Form < Views::Base
  def initialize(address:)
    @address = address
  end

  def view_template
    action = @address.persisted? ? "edit" : "new"
    render PageHeader.new(title: t(".title.#{action}"), back_path: business_profile_path)

    form_with(model: @address, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        field(f, :label, t(".label"), placeholder: t(".label_example"), hint: t(".label_hint"))
        field(f, :postal_code, t(".postal_code"), placeholder: "150-0001")
        field(f, :address, t(".address"))
        # The default stays the default until another takes over, so it has nothing to tick.
        unless @address.is_default_in_database
          label(class: "mb-4 inline-flex items-center gap-2 text-sm text-ink") do
            f.check_box :is_default, class: CHECKBOX
            plain t(".is_default")
          end
        end

        div(class: "flex gap-3 pt-4") do
          f.submit(@address.persisted? ? t("common.update") : t("common.add"), class: Button.classes)
          a(href: business_profile_path, class: Button.classes(variant: :secondary)) { t("common.cancel") }
        end
      end
    end
  end

  private

  def field(f, attr, label, hint: nil, **opts)
    div(class: "mb-4") do
      f.label attr, label, class: LABEL
      f.text_field attr, class: "block w-full #{INPUT}", **opts
      p(class: "mt-1 text-sm text-muted") { hint } if hint
      @address.errors[attr].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
    end
  end
end
