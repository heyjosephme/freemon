# frozen_string_literal: true

class Views::Clients::Form < Views::Base
  def initialize(client:)
    @client = client
  end

  def view_template
    form_with(model: @client, class: "max-w-2xl space-y-6") do |f|
      render Card.new do
        field(f, :name, "名前 (Name)", placeholder: "例: 株式会社テックコープ")
        div(class: "mb-4") do
          f.label :honorific, "敬称 (Honorific)", class: LABEL
          f.select :honorific, Client::HONORIFIC_LABELS.map { |key, label| [ label, key ] }, {}, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { "会社・団体は「御中」、個人は「様」です。" }
        end
        div(class: "mb-4") do
          f.label :payment_terms, "支払条件 (Payment terms)", class: LABEL
          f.select :payment_terms, Client::PAYMENT_TERMS_LABELS.map { |key, label| [ label, key ] }, { include_blank: "指定なし" }, class: "block w-full #{INPUT}"
          p(class: "mt-1 text-sm text-muted") { "指定すると、この取引先への請求書の支払期限を発行日から自動で入れます（あとで変更できます）。" }
        end
        field(f, :postal_code, "郵便番号 (Postal code)", placeholder: "100-0005")
        field(f, :address, "住所 (Address)")
        field(f, :notes, "メモ (Notes)", type: :text_area, rows: 3, hint: "書類には印字しません。")

        div(class: "flex gap-3 pt-4") do
          f.submit(@client.persisted? ? "更新" : "追加", class: Button.classes)
          a(href: clients_path, class: Button.classes(variant: :secondary)) { "キャンセル" }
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
