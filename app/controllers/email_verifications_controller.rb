# frozen_string_literal: true

# Confirming an email address, where the instance sends mail (Freemon::Mail;
# elsewhere these pages lead back to sign-in). Sign-up and the sign-in of
# someone not yet verified both end on `show`, the "check your inbox" page,
# having put the address in the cookie session; `create` is its resend button.
# The link in the mail opens `confirm`, a page with one button, and only that
# button (`verify`, a POST) does anything: programs that open the links of a
# mail to scan them only ever GET.
class EmailVerificationsController < ApplicationController
  include SignInPages

  allow_unauthenticated_access
  before_action :require_mail
  before_action :redirect_signed_in, only: %i[show create]
  rate_limit to: 5, within: 1.hour, only: :create, name: "verification-mail", store: Freemon::RateLimit,
             with: -> { redirect_to email_verification_path, alert: t("flash.sign_in_pages.try_later") }
  rate_limit to: 10, within: 3.minutes, only: %i[confirm verify], name: "verification-link", store: Freemon::RateLimit,
             with: -> { redirect_to new_session_path, alert: t("flash.sign_in_pages.try_later") }
  before_action :set_email_address, only: %i[show create]
  before_action :set_user_by_token, only: %i[confirm verify]

  def show
    render Views::EmailVerifications::Show.new(email_address: @email_address)
  end

  # Sends again whichever mail this address is due, so the page never says
  # "sent" about nothing: the link, or for an address that is verified already
  # (a sign-up for a registered address ends here too) the note that it has an
  # account.
  def create
    if (user = User.find_by(email_address: @email_address))
      (user.verified? ? RegistrationsMailer.already_registered(user) : RegistrationsMailer.verify(user)).deliver_later
    end

    redirect_to email_verification_path, notice: t("flash.email_verifications.resent")
  end

  # The link: changes nothing.
  def confirm
    render Views::EmailVerifications::Confirm.new(email_address: @user.email_address, token: params[:token])
  end

  # The button: verifies, opens the first book, signs in and lands on the dashboard.
  def verify
    @user.verify!
    session.delete(:verifying_email)
    start_new_session_for @user
    redirect_to root_path, notice: t("flash.email_verifications.verified")
  end

  private

  def require_mail
    redirect_to new_session_path unless Freemon::Mail.enabled?
  end

  # A link signs in once. Afterwards it says the address is verified, which
  # whoever holds the mail knows anyway, and leaves signing in to the password.
  def set_user_by_token
    @user = User.find_by_token_for(:email_verification, params[:token])

    if @user.nil?
      redirect_to new_session_path, alert: t("flash.email_verifications.invalid_link")
    elsif @user.verified?
      redirect_to new_session_path(email_address: @user.email_address), notice: t("flash.email_verifications.already_verified")
    end
  end

  def set_email_address
    @email_address = session[:verifying_email].presence or redirect_to new_session_path
  end
end
