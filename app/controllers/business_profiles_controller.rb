# frozen_string_literal: true

# 事業者情報: the single record of who issues 請求書 and 領収書. Its page shows
# the saved details, or the form while there are none yet. Nothing is saved
# until the form is submitted.
class BusinessProfilesController < ApplicationController
  def show
    business_profile = Current.book.profile
    if business_profile.persisted?
      render Views::BusinessProfiles::Show.new(business_profile: business_profile)
    else
      render Views::BusinessProfiles::Edit.new(business_profile: business_profile)
    end
  end

  def edit
    render Views::BusinessProfiles::Edit.new(business_profile: Current.book.profile)
  end

  def update
    business_profile = Current.book.profile
    if business_profile.update(business_profile_params)
      redirect_to business_profile_path, notice: t("flash.business_profiles.saved")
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
