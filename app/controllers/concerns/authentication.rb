# frozen_string_literal: true

# Every request needs a user and one of their books (Current.user,
# Current.book), unless the controller says otherwise with
# allow_unauthenticated_access. Rails' authentication generator, extended for
# the three ways an instance runs (Freemon::Mode):
#
#   hosted    the session cookie of someone who signed in.
#   personal  the same, but the app starts the session itself for the one
#             user of the database, and only for a request from this machine.
#             With no user or several it falls back to the login screen.
#   demo      no session at all: every visitor is given the demo's one book.
module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_authentication
    helper_method :authenticated?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private

  # The demo never looks at a session cookie: everyone gets the same book.
  def authenticated?
    (Freemon::Mode.demo? ? visit_demo : resume_session || sign_in_owner).present?
  end

  def require_authentication
    authenticated? || request_authentication
  end

  def resume_session
    Current.session || ((session = find_session) && use_session(session))
  end

  # The only place a request is turned into a Session.
  def find_session
    Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
  end

  def use_session(session)
    Current.session = session
    Current.user = session.user
    Current.book = book_of(session)
    session
  end

  # The book the session is looking at, as long as it is still one of the
  # user's; otherwise their first. Nobody is signed in without one: a user gets
  # it at sign-up, or where mail is on when their address is verified
  # (User#verify!). Opening one here is the backstop for whoever signed up
  # with mail on and signs in, unverified, after it was turned off.
  def book_of(session)
    session.user.books.find_by(id: session.book_id) || session.user.first_book!
  end

  # bin/freemon's instance: no login screen for its one user, on this machine.
  def sign_in_owner
    return unless Freemon::Mode.personal? && request.local?

    owner = Freemon::Personal.owner
    start_new_session_for(owner) if owner
  end

  # The public demo: nobody signs in, and everybody shares one book.
  def visit_demo
    Current.book = Freemon::Demo.book
    Current.user = Current.book&.user
    Current.book
  end

  def request_authentication
    return head(:service_unavailable) if Freemon::Mode.demo? # between a reset's delete and its reseed

    # Only somewhere a redirect can go back to: not the address a form was sent to.
    session[:return_to_after_authenticating] = request.url if request.get? || request.head?
    redirect_to new_session_path
  end

  def after_authentication_url
    session.delete(:return_to_after_authenticating) || root_url
  end

  def start_new_session_for(user)
    user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
      use_session(session)
      cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax }
      remember_locale(user.locale) # the sign-in page after ログアウト keeps their language
    end
  end

  def terminate_session
    Current.session&.destroy
    cookies.delete(:session_id)
  end
end
