# frozen_string_literal: true

class Views::Base < Components::Base
  # The `Views::Base` is an abstract class for all your views.

  # By default, it inherits from `Components::Base`, but you
  # can change that to `Phlex::HTML` if you want to keep views and
  # components independent.

  # More caching options at https://www.phlex.fun/components/caching
  def cache_store = Rails.cache

  # A cached fragment holds text, so it is cached once per language: every
  # key, whether built by `cache` or handed to `low_level_cache`, starts with
  # the locale it was rendered in.
  def low_level_cache(cache_key, **, &) = super([ I18n.locale, cache_key ], **, &)
end
