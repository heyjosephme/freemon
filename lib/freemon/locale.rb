# frozen_string_literal: true

module Freemon
  # The languages the interface speaks, and how a browser's preference is read.
  # Which one a request gets is decided in the Localization controller concern.
  module Locale
    # Each language's name, in that language: a switcher never translates them.
    NAMES = { "ja" => "日本語", "en" => "English", "zh-CN" => "简体中文" }.freeze

    # Chinese as written in Hong Kong, Macau and Taiwan is Traditional, which
    # the app doesn't have; those readers get the next language they asked for.
    TRADITIONAL_CHINESE = /\Azh-(hant|tw|hk|mo)\b/

    module_function

    def available = I18n.available_locales.map(&:to_s)

    def default = I18n.default_locale.to_s

    # [code, name] for a switcher, in the order the app lists them.
    def choices = NAMES.slice(*available).to_a

    # The available locale a stored or submitted value names, or nil.
    def normalize(value)
      available.find { |locale| locale.casecmp?(value.to_s) }
    end

    # The first language of an Accept-Language header that the app speaks, by
    # the browser's own order of preference, or nil.
    def from_accept_language(header)
      ranges = header.to_s.split(",").each_with_index.filter_map do |range, index|
        tag, *params = range.strip.split(";").map(&:strip)
        quality = params.filter_map { |param| param[/\Aq=([\d.]+)\z/i, 1] }.first
        quality = quality ? quality.to_f : 1.0
        [ tag.downcase, quality, index ] if tag.present? && quality.positive?
      end

      ranges.sort_by { |_tag, quality, index| [ -quality, index ] }.each do |tag, _quality, _index|
        locale = for_language_tag(tag)
        return locale if locale
      end
      nil
    end

    def for_language_tag(tag)
      candidate =
        case tag
        when /\Aja\b/ then "ja"
        when /\Aen\b/ then "en"
        when TRADITIONAL_CHINESE then nil
        when /\Azh\b/ then "zh-CN"
        end
      candidate if candidate && available.include?(candidate)
    end
  end
end
