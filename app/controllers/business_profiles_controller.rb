# frozen_string_literal: true

# 事業者情報: the single record of who issues 請求書 and 領収書. Nothing is
# saved until the form is submitted.
class BusinessProfilesController < ApplicationController
  def edit
    render Views::BusinessProfiles::Edit.new(business_profile: BusinessProfile.instance)
  end

  def update
    business_profile = BusinessProfile.instance
    if business_profile.update(business_profile_params)
      redirect_to edit_business_profile_path, notice: "事業者情報を保存しました。"
    else
      render Views::BusinessProfiles::Edit.new(business_profile: business_profile), status: :unprocessable_entity
    end
  end

  private

  def business_profile_params
    params.expect(business_profile: [ :trade_name, :name, :postal_code, :address, :phone, :email, :registration_number,
                                      :bank_name, :bank_branch, :bank_account_type, :bank_account_number, :bank_account_holder ])
  end
end
