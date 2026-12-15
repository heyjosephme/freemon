# frozen_string_literal: true

# The link sent to a new email address (AccountSettingsController#email, where
# the instance sends mail). As with the link of sign-up, opening it (`show`)
# changes nothing and shows one button, because programs that scan mail open
# links; the button (`update`, a POST) makes the pending address the address.
# Whoever holds the mail may be signed in or not, here or in another browser.
#
# Every way it can fail gets the same answer: a link that is made up, expired,
# used already, cancelled or replaced, and an address that turned out to be
# somebody else's.
class EmailChangesController < ApplicationController
  include SignInPages

  allow_unauthenticated_access
  before_action :require_mail
  rate_limit to: 10, within: 3.minutes, name: "email-change-link", store: Freemon::RateLimit,
             with: -> { redirect_to after_path, alert: t("flash.sign_in_pages.try_later") }
  before_action :set_user_by_token

  def show
    render Views::EmailChanges::Show.new(email_address: @user.unconfirmed_email_address, token: params[:token])
  end

  def update
    if @user.confirm_email_change
      redirect_to after_path(@user.email_address), notice: t("flash.email_changes.confirmed"), status: :see_other
    else
      refuse
    end
  end

  private

  def require_mail
    redirect_to new_session_path unless Freemon::Mail.enabled?
  end

  def set_user_by_token
    @user = User.find_by_token_for(:email_change, params[:token]) or refuse
  end

  def refuse
    redirect_to after_path, alert: t("flash.email_changes.invalid_link"), status: :see_other
  end

  # The account page for someone who is signed in, else the sign-in page.
  def after_path(email_address = nil)
    authenticated? ? account_settings_path : new_session_path(email_address: email_address)
  end
end
