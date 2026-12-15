# frozen_string_literal: true

# 事業者情報: the settings of the book's taxpayer. Its page shows the saved
# details with the book's addresses and bank accounts under them
# (BusinessAddressesController, BankAccountsController), or the form while
# nothing is saved yet. Nothing is saved until the form is submitted.
class BusinessProfilesController < ApplicationController
  def show
    business_profile = Current.book.profile
    if business_profile.persisted?
      render Views::BusinessProfiles::Show.new(business_profile: business_profile, cash_managed: Current.book.cash_managed?,
        addresses: Current.book.business_addresses.default_first, bank_accounts: Current.book.bank_accounts.default_first)
    else
      render Views::BusinessProfiles::Edit.new(business_profile: business_profile, cash_managed: Current.book.cash_managed?)
    end
  end

  def edit
    render Views::BusinessProfiles::Edit.new(business_profile: Current.book.profile, cash_managed: Current.book.cash_managed?)
  end

  def update
    business_profile = Current.book.profile
    if business_profile.update(business_profile_params)
      redirect_to business_profile_path, notice: t("flash.business_profiles.saved")
    else
      render Views::BusinessProfiles::Edit.new(business_profile: business_profile, cash_managed: Current.book.cash_managed?), status: :unprocessable_entity
    end
  end

  # 現金を管理する: a setting of the book itself, saved by its own small form,
  # so it works before any 事業者情報 has been saved.
  def cash
    Current.book.update!(cash_managed: params.expect(book: [ :cash_managed ])[:cash_managed])
    redirect_to business_profile_path, notice: t("flash.business_profiles.cash_#{Current.book.cash_managed? ? "on" : "off"}")
  end

  private

  def business_profile_params
    params.expect(business_profile: [ :trade_name, :name, :phone, :email, :registration_number, :registered_on ])
  end
end
