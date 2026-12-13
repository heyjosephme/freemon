# frozen_string_literal: true

# 事業者情報: the saved issuer details, as they're printed on 請求書 and 領収書.
class Views::BusinessProfiles::Show < Views::Base
  def initialize(business_profile:)
    @business_profile = business_profile
  end

  def view_template
    render PageHeader.new(title: "事業者情報 (Business Profile)", back_path: documents_path) do
      render Button.new(href: edit_business_profile_path, size: :sm) { "編集" }
    end

    div(class: "max-w-2xl space-y-6") do
      render Card.new(title: "発行者 (Issuer)") do
        dl(class: "grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2") do
          detail "屋号 (Trade name)", @business_profile.trade_name
          detail "氏名 (Name)", @business_profile.name
          detail "郵便番号 (Postal code)", @business_profile.postal_code.presence && "〒#{@business_profile.postal_code}"
          detail "住所 (Address)", @business_profile.address
          detail "電話番号 (Phone)", @business_profile.phone
          detail "メールアドレス (Email)", @business_profile.email
          detail "インボイス登録番号 (Registration number)", @business_profile.registration_number
        end
        unless @business_profile.registration_number
          p(class: "mt-4 text-sm text-muted") { "登録番号がないため、番号なしの請求書として発行します。" }
        end
      end

      render Card.new(title: "振込先 (Bank account)") do
        if @business_profile.bank_details?
          dl(class: "grid gap-x-8 gap-y-3 text-sm sm:grid-cols-2") do
            detail "銀行名 (Bank)", @business_profile.bank_name
            detail "支店名 (Branch)", @business_profile.bank_branch
            detail "口座種別 (Account type)", @business_profile.bank_account_type_label
            detail "口座番号 (Account number)", @business_profile.bank_account_number
            detail "口座名義 (Account holder)", @business_profile.bank_account_holder
          end
        else
          p(class: "text-sm text-muted") { "銀行名と口座番号が未登録のため、請求書に振込先は印字しません。" }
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
