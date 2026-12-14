# frozen_string_literal: true

module Freemon
  # Japanese and Chinese share code points but not glyph shapes, and a browser
  # chooses the shapes by language. So on a page in another language, the
  # Japanese in it (an official term's original, a standard account's name,
  # anything written with kana: Freemon::Glossary.japanese_pattern) is wrapped
  # in <span lang="ja" class="ja">: it is drawn with Japanese glyphs (the
  # stylesheet's :lang(ja) fonts) and read aloud as Japanese. The span has no
  # box of its own (.ja is display: contents), so inside a flex row it stays
  # part of the text around it instead of becoming an item by itself.
  #
  # It works on the finished page, so views just write their text. Only text
  # between tags is touched: never a tag or an attribute, nor the text of
  # elements that can't hold a <span> or are already marked as Japanese.
  module JapaneseMarkup
    TOKEN = /<!--.*?-->|<(?:[^>"']|"[^"]*"|'[^']*')*>|[^<]+|</m
    # Their text stays as it is: no markup is allowed inside, or it isn't prose.
    OPAQUE = %w[head script style textarea title select option svg].freeze
    VOID = %w[area base br col embed hr img input link meta source track wbr].freeze
    ALREADY_JAPANESE = /\slang=["']?ja["'\s>]/i

    module_function

    def mark(html, locale: I18n.locale)
      pattern = Glossary.japanese_pattern(locale)
      return html unless pattern&.match?(html)

      inside = nil # the element whose contents are being skipped, and how deep in it we are
      depth = 0
      html.gsub(TOKEN) do |token|
        if token.start_with?("<")
          name = token[%r{\A</?([a-zA-Z][\w-]*)}, 1]&.downcase
          closing = token.start_with?("</")
          if inside
            depth += (closing ? -1 : 1) if name == inside && !token.end_with?("/>")
            inside = nil if depth.zero?
          elsif name && !closing && !token.end_with?("/>") && VOID.exclude?(name) && (OPAQUE.include?(name) || token.match?(ALREADY_JAPANESE))
            inside = name
            depth = 1
          end
          token
        elsif inside
          token
        else
          token.gsub(pattern) { |japanese| %(<span lang="ja" class="ja">#{japanese}</span>) }
        end
      end
    end
  end
end
