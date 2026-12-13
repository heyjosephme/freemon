# frozen_string_literal: true

# 事業者情報: the issuer printed on every 請求書 and 領収書.
class Views::BusinessProfiles::Edit < Views::Base
  def initialize(business_profile:)
    @business_profile = business_profile
  end

  def view_template
    saved = @business_profile.persisted?
    render PageHeader.new(title: "事業者情報 (Business Profile)", back_path: saved ? business_profile_path : documents_path)

    form_with(model: @business_profile, url: business_profile_path, method: :patch, class: "max-w-2xl space-y-6") do |f|
      @business_profile.errors[:base].each { |error| p(class: "text-sm text-negative") { error } }

      render Card.new(title: "発行者 (Issuer)") do
        field(f, :trade_name, "屋号 (Trade name)", hint: "屋号か氏名のどちらかは必要です。両方あれば両方を印字します。")
        field(f, :name, "氏名 (Name)")
        field(f, :postal_code, "郵便番号 (Postal code)", placeholder: "150-0001")
        field(f, :address, "住所 (Address)")
        field(f, :phone, "電話番号 (Phone)")
        field(f, :email, "メールアドレス (Email)", type: :email_field)
        field(f, :registration_number, "インボイス登録番号 (Registration number)", placeholder: "T1234567890123",
          hint: "適格請求書発行事業者の登録番号です。空欄なら番号なしの請求書になります。")
      end

      render Card.new(title: "振込先 (Bank account)") do
        p(class: "mb-4 text-sm text-muted") { "請求書に印字します。銀行名と口座番号が空欄なら印字しません。" }
        field(f, :bank_name, "銀行名 (Bank)")
        field(f, :bank_branch, "支店名 (Branch)")
        div(class: "mb-4") do
          f.label :bank_account_type, "口座種別 (Account type)", class: LABEL
          f.select :bank_account_type, BusinessProfile::BANK_ACCOUNT_TYPE_LABELS.map { |key, label| [ label, key ] }, {}, class: "block w-full #{INPUT}"
        end
        field(f, :bank_account_number, "口座番号 (Account number)")
        field(f, :bank_account_holder, "口座名義 (Account holder)", placeholder: "ヤマダ タロウ")

        div(class: "flex items-center gap-4 pt-4") do
          f.submit("保存", class: Button.classes)
          a(href: business_profile_path, class: LINK) { "キャンセル" } if saved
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
