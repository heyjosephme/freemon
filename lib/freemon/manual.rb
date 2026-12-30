# frozen_string_literal: true

require "kramdown"

module Freemon
  # The documents kept beside the books (docs/yuryo_denshi_choubo.md, step 8):
  # システム概要書, 操作説明書, a 事務手続の規程 to fill in, and what the user
  # has to do themselves. They are Markdown files in docs/manual, in Japanese
  # whatever language the interface is in (they are papers for a Japanese tax
  # office), and the app shows them itself, so they can be read and printed
  # with no internet.
  #
  # A document is written once and filled in when it is shown:
  #
  #   {{product}}        the product's name (config.x.product_name: the one place it is written)
  #   {{version}}        the commit this instance runs (Freemon::Version), or that there is none
  #   {{updated}}        the document's own date, from its front matter
  #   {{late_months}}    after how many months an entry is marked 後日入力
  #   {{history_short}}  how many versions a history page lists before "show the rest"
  #   [[名前]]           a screen, menu or button, exactly as the interface names it: ManualTest
  #                      checks each one against the Japanese locale files and the glossary
  #   <!-- personal --> … <!-- /personal -->, <!-- hosted --> … <!-- /hosted -->
  #                      what differs between an instance on the reader's own computer and one
  #                      somebody runs for them: only the reader's own is shown
  #
  # `_header.md` is the line under each title; `_note.md` (what the document is and is not)
  # closes each one. A `form: true` document is a form to print and fill in: it has neither.
  class Manual
    DIR = Rails.root.join("docs/manual")
    SLUGS = %w[system-overview operations procedures-template your-part].freeze
    FRONT_MATTER = /\A---\n(.*?)\n---\n/m
    UI_NAME = /\[\[(.+?)\]\]/
    MODES = %w[personal hosted].freeze
    BLOCK = %r{<!-- (#{MODES.join("|")}) -->\n(.*?)<!-- /\1 -->\n?}m

    attr_reader :slug, :title, :summary, :updated

    def self.all = SLUGS.map { |slug| new(slug) }

    def self.find(slug) = (new(slug) if SLUGS.include?(slug))

    def self.product_name = Rails.configuration.x.product_name

    # The file's front matter and what follows it.
    def self.read(name)
      text = DIR.join("#{name}.md").read
      [ YAML.safe_load(text[FRONT_MATTER, 1].to_s, permitted_classes: [ Date ]) || {}, text.sub(FRONT_MATTER, "") ]
    end

    def initialize(slug)
      @slug = slug
      matter, @body = self.class.read(slug)
      @title, @summary, @updated, @form = matter.values_at("title", "summary", "updated", "form")
    end

    def form? = @form == true

    # The Markdown as written, for the tests that read what the documents say.
    def source = @body

    # The line under the title: the software, its version, the document's date.
    def header(mode:) = render(self.class.read("_header").last, mode: mode)

    def body(mode:) = render(@body, mode: mode)

    # What the document is and is not.
    def note(mode:) = render(self.class.read("_note").last, mode: mode)

    private

    # `mode` is whose instance this is, "personal" or "hosted": the other's blocks are left out.
    def render(markdown, mode:)
      text = markdown.gsub(BLOCK) { Regexp.last_match(1) == mode ? Regexp.last_match(2) : "" }
      text = text.gsub(/\{\{(\w+)\}\}/) { ERB::Util.html_escape(values.fetch(Regexp.last_match(1))) }
      text = text.gsub(UI_NAME) { %(<span class="ui-name">#{ERB::Util.html_escape(Regexp.last_match(1))}</span>) }
      Kramdown::Document.new(text, auto_ids: false, smart_quotes: %w[apos apos quot quot], typographic_symbols: { hellip: "...", mdash: "---", ndash: "--" }).to_html
    end

    def values
      { "product" => self.class.product_name,
        "version" => Freemon::Version.current&.first(7) || self.class.read("_header").first.fetch("no_version"),
        "updated" => @updated.to_s,
        "late_months" => JournalEntry::LATE_AFTER_MONTHS.to_s,
        "history_short" => ShowsLedgerHistory::SHORT.to_s }
    end
  end
end
