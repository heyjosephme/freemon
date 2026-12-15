# frozen_string_literal: true

# 振込先: the book's bank accounts, listed on 事業者情報. One is the default
# (DefaultInBook); 請求書 already issued keep the account they were issued
# with whatever happens here.
class BankAccountsController < ApplicationController
  before_action :set_bank_account, only: [ :edit, :update, :destroy, :make_default ]

  def new
    render Views::BankAccounts::Form.new(bank_account: bank_accounts.new)
  end

  def create
    @bank_account = bank_accounts.new(bank_account_params)
    if @bank_account.save
      redirect_to business_profile_path, notice: t("flash.bank_accounts.created")
    else
      render Views::BankAccounts::Form.new(bank_account: @bank_account), status: :unprocessable_entity
    end
  end

  def edit
    render Views::BankAccounts::Form.new(bank_account: @bank_account)
  end

  def update
    if @bank_account.update(bank_account_params)
      redirect_to business_profile_path, notice: t("flash.bank_accounts.updated")
    else
      render Views::BankAccounts::Form.new(bank_account: @bank_account), status: :unprocessable_entity
    end
  end

  def destroy
    @bank_account.destroy!
    redirect_to business_profile_path, notice: t("flash.bank_accounts.deleted")
  end

  def make_default
    @bank_account.make_default!
    redirect_to business_profile_path, notice: t("flash.bank_accounts.made_default")
  end

  private

  # The current book's: another book's id is a 404.
  def bank_accounts = Current.book.bank_accounts

  def set_bank_account
    @bank_account = bank_accounts.find(params[:id])
  end

  def bank_account_params
    params.expect(bank_account: [ :label, :bank_name, :branch, :account_type, :number, :holder, :is_default ])
  end
end
