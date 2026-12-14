# frozen_string_literal: true

class SessionsController < ApplicationController
  include SignInPages

  allow_unauthenticated_access only: %i[new create]
  before_action :redirect_signed_in, only: %i[new create]
  rate_limit to: 10, within: 3.minutes, only: :create, name: "sign-in", store: Freemon::RateLimit,
             with: -> { redirect_to new_session_path, alert: t("flash.sign_in_pages.try_later") }

  def new
    render Views::Sessions::New.new(email_address: params[:email_address])
  end

  # One answer for a wrong password and for an address nobody has registered.
  # authenticate_by takes as long either way.
  def create
    if (user = User.authenticate_by(params.permit(:email_address, :password)))
      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_path(email_address: params[:email_address].to_s.first(254)), alert: t("flash.sessions.invalid")
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path, status: :see_other
  end
end
