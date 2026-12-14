# frozen_string_literal: true

# The pages a signed-out person sees: sign-in and password reset. They have no
# sidebar, and there is nothing to do on them for someone who is already in
# (which is everyone, on an instance without a login screen).
module SignInPages
  extend ActiveSupport::Concern

  TRY_LATER = "試行回数が多すぎます。しばらくしてからもう一度お試しください。"

  included do
    before_action { @bare_layout = true }
  end

  private

  def redirect_signed_in
    redirect_to root_path if authenticated?
  end
end
