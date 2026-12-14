# frozen_string_literal: true

# Which language a request is answered in (Freemon::Locale lists them):
#
#   signed in   the user's own setting (users.locale), in every mode but the
#               demo, whose one user is everybody's.
#   personal    the owner's setting even before the app has signed them in;
#               never the browser's.
#   otherwise   (signed out, and the demo) the choice the switcher left in the
#               `locale` cookie, else the browser's Accept-Language, else
#               Japanese.
#
# The switcher (LocalesController) writes the user when there is one and the
# cookie always, so the sign-in page after ログアウト stays in that language.
module Localization
  extend ActiveSupport::Concern

  LOCALE_COOKIE = :locale

  included do
    # Before everything else, so a refusal by a rate limit or by the
    # sign-in check is already in the right language.
    around_action :use_locale
    after_action :mark_japanese_text
  end

  private

  def use_locale(&)
    I18n.with_locale(locale_for_request, &)
  end

  # On an English or Chinese page, the Japanese in it is marked as Japanese.
  def mark_japanese_text
    return unless response.media_type == "text/html" && response.body.present?

    response.body = Freemon::JapaneseMarkup.mark(response.body)
  end

  def locale_for_request
    Freemon::Locale.normalize(account_locale) || visitor_locale
  end

  # The setting of whoever this request belongs to, when that is one person.
  def account_locale
    return if Freemon::Mode.demo?

    authenticated? # resumes the session, which is where Current.user comes from
    Current.user&.locale || (Freemon::Personal.owner&.locale if Freemon::Mode.personal?)
  end

  def visitor_locale
    return Freemon::Locale.default if Freemon::Mode.personal?

    Freemon::Locale.normalize(cookies[LOCALE_COOKIE]) ||
      Freemon::Locale.from_accept_language(request.headers["Accept-Language"]) ||
      Freemon::Locale.default
  end

  def remember_locale(locale)
    cookies.permanent[LOCALE_COOKIE] = { value: locale.to_s, httponly: true, same_site: :lax }
  end
end
