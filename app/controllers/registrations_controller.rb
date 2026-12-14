# frozen_string_literal: true

# アカウント作成: a new user, their first book and this year in it, so the
# first thing they see is a dashboard. Only while sign-up is open
# (Freemon::Mode.open_signup?); otherwise the page doesn't exist.
class RegistrationsController < ApplicationController
  include SignInPages

  allow_unauthenticated_access
  before_action :redirect_signed_in
  before_action :require_open_signup
  rate_limit to: 5, within: 1.hour, only: :create, name: "sign-up", store: Freemon::RateLimit,
             with: -> { redirect_to sign_up_path, alert: t("flash.sign_in_pages.try_later") }

  def new
    render Views::Registrations::New.new(user: User.new)
  end

  def create
    # In the language the sign-up page was showing.
    user = User.register(params.permit(:email_address, :password, :password_confirmation).merge(locale: I18n.locale.to_s))

    if user.persisted?
      year = user.books.sole.fiscal_years.create!(year: FiscalYear.current_year)
      start_new_session_for user
      redirect_to root_path, notice: t("flash.registrations.welcome", year: year.year)
    else
      hide_whether_registered(user)
      render Views::Registrations::New.new(user: user), status: :unprocessable_entity
    end
  end

  private

  def require_open_signup
    head :not_found unless Freemon::Mode.open_signup?
  end

  # "This address is taken" would tell anyone who asks whose addresses are
  # registered. It is never said: other mistakes are reported as usual, and
  # when the address was the only problem the refusal gives no reason. (A
  # sign-up that works signs the person straight in, so a refusal can't be made
  # to look like success; that would take confirming addresses by email.)
  def hide_whether_registered(user)
    taken = user.errors.where(:email_address, :taken)
    return if taken.empty?

    taken.each { |error| user.errors.delete(:email_address, error.type) }
    flash.now[:alert] = t("flash.registrations.refused") if user.errors.empty?
  end
end
