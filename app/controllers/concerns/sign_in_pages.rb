# frozen_string_literal: true

# The pages a signed-out person sees: sign-in and password reset. They have no
# sidebar, and there is nothing to do on them for someone who is already in,
# which is everyone in the demo and the owner of a personal instance.
module SignInPages
  extend ActiveSupport::Concern

  TRY_LATER = "試行回数が多すぎます。しばらくしてからもう一度お試しください。"

  included do
    before_action { @bare_layout = true }
  end

  private

  def redirect_signed_in
    if authenticated?
      redirect_to root_path
    elsif Freemon::Mode.demo?
      head :service_unavailable # the demo has no accounts to sign in to
    end
  end
end
