# frozen_string_literal: true

module Freemon
  # The official terms of config/glossary.yml, in the language being read:
  # the original alone in Japanese, and the translation followed by the
  # original everywhere else, so what the interface says can be matched against
  # the tax office's forms. One place, so no term is translated two ways.
  #
  #   Freemon::Glossary.term(:blue_return)   # "青色申告" / "Blue return (青色申告)"
  #
  # Views and components call it as term(:blue_return) (Components::Translating).
  module Glossary
    FILE = Rails.root.join("config/glossary.yml")
    ORIGINAL = "ja"
    # Kana is only ever Japanese: a run of text with any in it is Japanese throughout.
    JAPANESE_SCRIPT = /[\p{Han}\p{Hiragana}\p{Katakana}\u30FC\u3005\u3006]/ # with the long vowel and iteration marks
    WITH_KANA = /#{JAPANESE_SCRIPT}*[\p{Hiragana}\p{Katakana}]#{JAPANESE_SCRIPT}*/

    Entry = Data.define(:key, :texts, :everyday) do
      def original = texts.fetch(ORIGINAL)
      def translation(locale) = texts[locale.to_s]
    end

    class UnknownTerm < KeyError; end

    module_function

    def entries
      @entries ||= YAML.load_file(FILE).to_h do |key, fields|
        [ key.to_sym, Entry.new(key: key.to_sym, texts: fields.except("everyday").freeze, everyday: fields["everyday"] == true) ]
      end.freeze
    end

    def entry(key) = entries.fetch(key.to_sym) { raise UnknownTerm, "#{key} is not in config/glossary.yml" }

    def original(key) = entry(key).original

    # The term as the interface writes it in `locale`.
    def term(key, locale: I18n.locale)
      found = entry(key)
      gloss(found.translation(locale), found.original, locale: locale)
    end

    # The term whose original is exactly `text` (an account's stored name), or nil.
    def term_for(text, locale: I18n.locale)
      found = by_original[text] and term(found.key, locale: locale)
    end

    # A translation followed by the Japanese it stands for, as every term is
    # written: "Rent & office (地代家賃)". Just the one when there is no
    # translation, when they are written the same (所得税 in Chinese), or in Japanese.
    def gloss(translation, original, locale: I18n.locale)
      return original if locale.to_s == ORIGINAL || translation.blank? || translation == original

      with_original(translation, original, locale: locale)
    end

    # "text (original)", in the brackets of the language being written.
    def with_original(text, original, locale: I18n.locale)
      locale.to_s.start_with?("zh") ? "#{text}（#{original}）" : "#{text} (#{original})"
    end

    # What is Japanese inside a page in another language (see
    # Freemon::JapaneseMarkup): the originals of the glossary, longest first,
    # and any run of text with kana in it. A term written the same in that
    # language isn't singled out. Nil for Japanese.
    def japanese_pattern(locale = I18n.locale)
      return if locale.to_s == ORIGINAL

      (@japanese_patterns ||= {})[locale.to_s] ||= begin
        originals = entries.values.reject { |found| found.translation(locale) == found.original }.map(&:original)
        Regexp.union(WITH_KANA, *originals.sort_by { |original| -original.length })
      end
    end

    def by_original = @by_original ||= entries.values.index_by(&:original).freeze

    # For tests and for development, after the file has been edited.
    def reload! = @entries = @by_original = @japanese_patterns = nil
  end
end
