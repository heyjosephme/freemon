# frozen_string_literal: true

class Views::Clients::Form < Views::Base
  def initialize(client:)
    @client = client
  end

  def view_template
    form_with(model: @client, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        field(f, :name, t(".name"), placeholder: t(".name_example"))
        div(class: "mb-4") do
          f.label :honorific, t(".honorific"), class: LABEL
          f.select :honorific, Client.honorific_choices, {}, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { t(".honorific_hint") }
        end
        div(class: "mb-4") do
          f.label :payment_terms, t(".payment_terms"), class: LABEL
          f.select :payment_terms, Client.enum_choices(:payment_terms), { include_blank: t(".no_payment_terms") }, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { t(".payment_terms_hint") }
        end
        field(f, :postal_code, t(".postal_code"), placeholder: "100-0005")
        field(f, :address, t(".address"))
        field(f, :notes, t("common.notes"), type: :text_area, rows: 3, hint: t(".notes_hint"))

        div(class: "flex gap-3 pt-4") do
          f.submit(@client.persisted? ? t("common.update") : t("common.add"), class: Button.classes)
          a(href: clients_path, class: Button.classes(variant: :secondary)) { t("common.cancel") }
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
      @client.errors[attr].each { |error| p(class: "mt-1 text-sm text-negative") { error } }
    end
  end
end
