# frozen_string_literal: true

# The book's addresses, listed on 事業者情報. One is the default
# (DefaultInBook); documents already issued keep the address they were issued
# with whatever happens here.
class BusinessAddressesController < ApplicationController
  before_action :set_address, only: [ :edit, :update, :destroy, :make_default ]

  def new
    render Views::BusinessAddresses::Form.new(address: addresses.new)
  end

  def create
    @address = addresses.new(address_params)
    if @address.save
      redirect_to business_profile_path, notice: t("flash.business_addresses.created")
    else
      render Views::BusinessAddresses::Form.new(address: @address), status: :unprocessable_entity
    end
  end

  def edit
    render Views::BusinessAddresses::Form.new(address: @address)
  end

  def update
    if @address.update(address_params)
      redirect_to business_profile_path, notice: t("flash.business_addresses.updated")
    else
      render Views::BusinessAddresses::Form.new(address: @address), status: :unprocessable_entity
    end
  end

  def destroy
    @address.destroy!
    redirect_to business_profile_path, notice: t("flash.business_addresses.deleted")
  end

  def make_default
    @address.make_default!
    redirect_to business_profile_path, notice: t("flash.business_addresses.made_default")
  end

  private

  # The current book's: another book's id is a 404.
  def addresses = Current.book.business_addresses

  def set_address
    @address = addresses.find(params[:id])
  end

  def address_params
    params.expect(business_address: [ :label, :postal_code, :address, :is_default ])
  end
end
