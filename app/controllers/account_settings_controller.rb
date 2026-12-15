# frozen_string_literal: true

# アカウント設定 (/account): what belongs to the person who signs in and to none
# of their books. Their name and language, and on a hosted instance their
# password and email address, each of which asks for the current password.
#
# The personal instance has nobody signing in, so no password or address to
# change: those two actions don't exist there. The demo's one user is
# everybody's, and the page doesn't exist at all.
#
# Not AccountsController: that one is 勘定科目, the chart of accounts.
class AccountSettingsController < ApplicationController
  before_action :not_in_the_demo
  before_action :hosted_only, only: %i[password email cancel_email]
  # Each try is a guess at the current password.
  rate_limit to: 10, within: 3.minutes, only: %i[password email], name: "account-credentials", store: Freemon::RateLimit,
             with: -> { redirect_to account_settings_path, alert: t("flash.sign_in_pages.try_later") }
  before_action :set_user

  def show
    render page
  end

  # 表示名 and the language.
  def update
    if @user.update(params.expect(user: [ :display_name, :locale ]))
      remember_locale(@user.locale) # as the switcher does: the sign-in page after ログアウト follows
      # Said in the language they just chose, which this request isn't in yet.
      redirect_to account_settings_path, notice: t("flash.account_settings.updated", locale: @user.locale), status: :see_other
    else
      render page(failed: :profile), status: :unprocessable_entity
    end
  end

  # A new password ends every other session and keeps this one.
  def password
    if new_password? && @user.update(password_challenge: current_password, password: params[:password].to_s,
                                     password_confirmation: params[:password_confirmation].to_s)
      @user.sessions.where.not(id: Current.session.id).destroy_all
      redirect_to account_settings_path, notice: t("flash.account_settings.password_changed"), status: :see_other
    else
      render page(failed: :password), status: :unprocessable_entity
    end
  end

  # A new address. Where the instance sends mail (Freemon::Mail) it only
  # becomes the address once the link sent to it is confirmed
  # (EmailChangesController); until then signing in is with the old one, which
  # is told that a change was asked for. An address that is another account's
  # gets no link: its owner is sent a short notice instead, as a registered
  # address is at sign-up. The person asking sees the same either way (the
  # same page, the same pending change, the same notice to their old address,
  # after one lookup and two queued mails), so nothing tells them the address
  # is taken. Without mail there is nothing to wait for, and an address that
  # can't be had is refused without a reason, as at sign-up.
  def email
    if !@user.update(unconfirmed_email_address: params[:email_address].to_s, password_challenge: current_password)
      render page(failed: :email), status: :unprocessable_entity
    elsif Freemon::Mail.enabled?
      owner = User.find_by(email_address: @user.unconfirmed_email_address)
      (owner ? AccountMailer.address_in_use(owner) : AccountMailer.confirm_email_change(@user)).deliver_later
      AccountMailer.email_change_requested(@user).deliver_later
      redirect_to account_settings_path, status: :see_other,
                                         notice: t("flash.account_settings.email_pending", email_address: @user.unconfirmed_email_address)
    elsif @user.confirm_email_change(verified: false)
      redirect_to account_settings_path, notice: t("flash.account_settings.email_changed"), status: :see_other
    else
      redirect_to account_settings_path, alert: t("flash.account_settings.email_refused"), status: :see_other
    end
  end

  # Drops a change that is waiting; its link stops working.
  def cancel_email
    @user.abandon_email_change
    redirect_to account_settings_path, notice: t("flash.account_settings.email_change_cancelled"), status: :see_other
  end

  private

  def not_in_the_demo
    head :not_found if Freemon::Mode.demo?
  end

  def hosted_only
    head :not_found unless Freemon::Mode.hosted?
  end

  # A copy of the signed-in user, so that what a refused form holds (a name
  # that is too long) isn't what the sidebar shows.
  def set_user
    @user = User.find(Current.user.id)
  end

  def page(failed: nil)
    Views::AccountSettings::Show.new(user: @user, credentials: Freemon::Mode.hosted?, mail: Freemon::Mail.enabled?, failed: failed)
  end

  def current_password = params[:current_password].to_s

  # has_secure_password takes an empty password to mean "no change".
  def new_password?
    return true if params[:password].present?

    @user.password_challenge = current_password
    @user.validate
    @user.errors.add(:password, :blank)
    false
  end
end
