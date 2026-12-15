# frozen_string_literal: true

# 事業者情報: the settings of the book's taxpayer. Its page shows the saved
# details with the book's addresses and bank accounts under them
# (BusinessAddressesController, BankAccountsController), or the form while
# nothing is saved yet. Nothing is saved until the form is submitted.
class BusinessProfilesController < ApplicationController
  def show
    business_profile = Current.book.profile
    if business_profile.persisted?
      render Views::BusinessProfiles::Show.new(business_profile: business_profile,
        addresses: Current.book.business_addresses.default_first, bank_accounts: Current.book.bank_accounts.default_first)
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
    params.expect(business_profile: [ :trade_name, :name, :phone, :email, :registration_number, :registered_on ])
  end
end
