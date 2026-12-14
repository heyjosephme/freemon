# frozen_string_literal: true

# The language switcher, for anyone: signed in or not, and the demo's visitors.
class LocalesController < ApplicationController
  allow_unauthenticated_access

  def update
    locale = Freemon::Locale.normalize(params[:locale])
    return head(:unprocessable_entity) unless locale

    # The demo's one user is shared, so a visitor's choice stays in their cookie.
    Current.user.update!(locale: locale) if !Freemon::Mode.demo? && authenticated?
    remember_locale(locale)
    redirect_back_or_to root_path, status: :see_other
  end
end
