# frozen_string_literal: true

# アカウント作成: a new user, their first book and this year in it, so the
# first thing they see is a dashboard. Only while sign-up is open
# (Freemon::Mode.open_signup?); otherwise the page doesn't exist.
#
# Where the instance sends mail (Freemon::Mail) nobody is signed in from here,
# and only the user is made: the address gets a link first, the book comes
# when it is confirmed (User#verify!), and the answer is the same "check your
# inbox" page whether or not the address was already registered. Without mail
# there is no way to check an address, and sign-up signs in directly.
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
    attributes = params.permit(:email_address, :password, :password_confirmation).merge(locale: I18n.locale.to_s)
    return create_by_mail(User.new(attributes)) if Freemon::Mail.enabled?

    user = User.register(attributes)
    if user.persisted?
      user.books.sole.fiscal_years.create!(year: FiscalYear.current_year)
      start_new_session_for user
      redirect_to root_path, notice: t("flash.registrations.welcome", year: FiscalYear.current_year)
    else
      hide_whether_registered(user)
      render Views::Registrations::New.new(user: user), status: :unprocessable_entity
    end
  end

  private

  def require_open_signup
    head :not_found unless Freemon::Mode.open_signup?
  end

  # A new address is sent its link; a registered one is told, in its own
  # inbox, that it has an account. The browser is answered the same way both
  # times. Mistakes that have nothing to do with who is registered (a short
  # password, a malformed address) are still reported on the form, and read the
  # same for a registered address as for a new one.
  #
  # The two branches also cost about the same, so the time the answer takes
  # doesn't tell them apart: each has hashed the submitted password once (the
  # password setter of has_secure_password does, when the form is read, so
  # nothing is hashed again here), each then makes one query on users (an
  # INSERT, or a SELECT) and queues one mail. No book is made here.
  # EmailVerificationTest counts both.
  def create_by_mail(user)
    if user.save
      RegistrationsMailer.verify(user).deliver_later
    else
      user.errors.delete(:email_address, :taken)
      return render(Views::Registrations::New.new(user: user), status: :unprocessable_entity) if user.errors.any?

      RegistrationsMailer.already_registered(User.find_by!(email_address: user.email_address)).deliver_later
    end

    session[:verifying_email] = user.email_address
    redirect_to email_verification_path
  end

  # Without mail: "this address is taken" would tell anyone who asks whose
  # addresses are registered. It is never said: other mistakes are reported as
  # usual, and when the address was the only problem the refusal gives no
  # reason. (A sign-up that works signs the person straight in, so a refusal
  # can't be made to look like success; that takes confirming addresses by
  # mail, which is what happens above when there is mail.)
  def hide_whether_registered(user)
    taken = user.errors.where(:email_address, :taken)
    return if taken.empty?

    taken.each { |error| user.errors.delete(:email_address, error.type) }
    flash.now[:alert] = t("flash.registrations.refused") if user.errors.empty?
  end
end
