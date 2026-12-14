# frozen_string_literal: true

# Every request needs a signed-in user, unless the controller says otherwise
# with allow_unauthenticated_access. From Rails' authentication generator,
# plus the instance's mode (Freemon::Mode): only a hosted instance asks people
# to sign in.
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

  def authenticated? = resume_session.present? || open_instance?

  def require_authentication
    resume_session || open_instance? || request_authentication
  end

  # The personal instance and the public demo have no login screen.
  def open_instance? = !Freemon::Mode.hosted?

  def resume_session
    Current.session ||= find_session
    Current.user ||= Current.session&.user
    Current.session
  end

  # The only place a request is turned into a Session.
  def find_session
    Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
  end

  def request_authentication
    # Only somewhere a redirect can go back to: not the address a form was sent to.
    session[:return_to_after_authenticating] = request.url if request.get? || request.head?
    redirect_to new_session_path
  end

  def after_authentication_url
    session.delete(:return_to_after_authenticating) || root_url
  end

  def start_new_session_for(user)
    user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
      Current.session = session
      Current.user = user
      cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax }
    end
  end

  def terminate_session
    Current.session&.destroy
    cookies.delete(:session_id)
  end
end
