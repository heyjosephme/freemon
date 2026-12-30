# frozen_string_literal: true

require "test_helper"

# Official terms (config/glossary.yml) are shown as the translation followed
# by the Japanese original in every language but Japanese, and always in the
# glossary's own wording: in labels by construction (term(:key)), and in the
# sentences of config/locales by the checks here.
class GlossaryTest < ActionDispatch::IntegrationTest
  FIELDS = %w[ja en zh-CN everyday].freeze
  SOURCES = Dir[Rails.root.join("{app,lib/freemon}/**/*.rb")].freeze
  CJK = /[\p{Han}\p{Hiragana}\p{Katakana}]/

  # Translations that may hold Japanese that is not a term: examples of what
  # a user would type. Keys ending in "example" are these by convention.
  EXAMPLE = /example\z/

  YEAR_OF_BOOKS = "確定申告年度 is the app's own name for a year of books, which the other languages just call a year"

  # "locale key" => why its Japanese names a term that its translations don't spell out.
  UNGLOSSED = {
    "views.fiscal_years.tax_reserve.timing" => "納付時期 (when a tax is paid) only contains 納付時, the 消費税 timing",
    "views.fiscal_years.index.empty" => YEAR_OF_BOOKS,
    "views.fiscal_years.new.title" => YEAR_OF_BOOKS,
    "flash.fiscal_years.created" => YEAR_OF_BOOKS,
    "flash.fiscal_years.updated" => YEAR_OF_BOOKS,
    "flash.fiscal_years.destroyed" => YEAR_OF_BOOKS
  }.freeze

  # --- the file

  test "every term has its original and a rendering in every language of the interface" do
    Freemon::Glossary.entries.each_value do |entry|
      assert_match(/\A[a-z][a-z0-9_]*\z/, entry.key.to_s)
      assert_empty YAML.load_file(Freemon::Glossary::FILE).fetch(entry.key.to_s).keys - FIELDS, "#{entry.key} has a field the glossary doesn't know"
      I18n.available_locales.each do |locale|
        assert entry.translation(locale).to_s.strip.present?, "#{entry.key} has no #{locale}"
      end
    end
  end

  test "no original appears twice: a term has one entry, so one wording" do
    repeated = Freemon::Glossary.entries.values.map(&:original).tally.select { |_original, count| count > 1 }

    assert_empty repeated.keys
  end

  test "every standard account is in the glossary under its stored name" do
    missing = ChartOfAccounts::DEFAULTS.map { |attributes| attributes[:name] } - Freemon::Glossary.by_original.keys

    assert_empty missing
  end

  # --- how a term is written

  test "a term is its original in Japanese, and the translation followed by the original elsewhere" do
    assert_equal "青色申告特別控除", Freemon::Glossary.term(:blue_return_special_deduction, locale: :ja)
    assert_equal "Blue-return special deduction (青色申告特別控除)", Freemon::Glossary.term(:blue_return_special_deduction, locale: :en)

    I18n.with_locale(:en) { assert_equal "Balance sheet (貸借対照表)", Freemon::Glossary.term(:balance_sheet) }
    assert_equal "貸借対照表", Freemon::Glossary.term(:balance_sheet)
  end

  test "Chinese sets the original in full-width brackets, and writes a term once when it is the same in both" do
    assert_equal "蓝色申报（青色申告）", Freemon::Glossary.gloss("蓝色申报", "青色申告", locale: "zh-CN")
    assert_equal "所得税", Freemon::Glossary.gloss("所得税", "所得税", locale: "zh-CN")
  end

  test "a term in Chinese is the translation, then the original in full-width brackets" do
    assert_equal "蓝色申报（青色申告）", Freemon::Glossary.term(:blue_return, locale: "zh-CN")
    assert_equal "所得税", Freemon::Glossary.term(:income_tax, locale: "zh-CN") # written the same: once
    assert_equal "住民税", Freemon::Glossary.term(:resident_tax, locale: :"zh-CN")
    I18n.with_locale(:"zh-CN") do
      assert_equal "102 普通存款（普通預金）", book.accounts.find_by!(code: "102").display_name
      assert_equal "房租・办公室（地代家賃）", Expense.category_label("office")
      assert_equal "水电燃气费（水道光熱費）", Expense.category_label("utilities")
    end
  end

  test "on a Chinese page a term written the same in both languages is not singled out as Japanese" do
    marked = Freemon::JapaneseMarkup.mark("<p>所得税 和 蓝色申报（青色申告）</p>", locale: :"zh-CN")

    assert_equal '<p>所得税 和 蓝色申报（<span lang="ja" class="ja">青色申告</span>）</p>', marked
  end

  test "asking for a term that isn't in the glossary is an error, not a blank" do
    assert_raises(Freemon::Glossary::UnknownTerm) { Freemon::Glossary.term(:no_such_term) }
  end

  test "every term the code asks for is in the glossary, and every term is used" do
    asked = SOURCES.flat_map { |file| File.read(file).scan(/(?<![\w.])(?:Freemon::Glossary\.)?term\(:([a-z0-9_]+)/).flatten }.map(&:to_sym).uniq
    assert_empty asked - Freemon::Glossary.entries.keys, "not in config/glossary.yml"

    # Used: named in the code, a standard account's name, or written in a sentence.
    code = SOURCES.map { |file| File.read(file) }.join
    sentences = translations.values.flat_map(&:values).join("\n")
    unused = Freemon::Glossary.entries.values.reject do |entry|
      code.include?(":#{entry.key}") || ChartOfAccounts::DEFAULTS.any? { |attributes| attributes[:name] == entry.original } ||
        sentences.include?(entry.original)
    end
    assert_empty unused.map(&:key), "Nothing shows these terms. Remove them from the glossary, or use them."
  end

  # --- accounts and their types

  test "a standard account is shown through the glossary, and its stored name stays Japanese" do
    deposits = book.accounts.find_by!(code: "102")

    assert_equal "普通預金", deposits.name
    assert_equal "102 普通預金", deposits.display_name
    I18n.with_locale(:en) { assert_equal "102 Ordinary deposits (普通預金)", deposits.display_name }
    assert_equal "Ordinary deposits", deposits.name_en # what a new book's accounts are given
  end

  test "an account the user named or renamed is shown as they wrote it" do
    own = book.accounts.create!(code: "599", name: "研究費", name_en: "Research", account_type: :expense)
    plain = book.accounts.create!(code: "598", name: "会議費", account_type: :expense)
    renamed = book.accounts.find_by!(code: "101").tap { |account| account.update!(name: "手元現金") }

    assert_equal [ "研究費", "会議費", "手元現金" ], [ own, plain, renamed ].map(&:label)
    I18n.with_locale(:en) { assert_equal [ "Research (研究費)", "会議費", "Cash (手元現金)" ], [ own, plain, renamed ].map(&:label) }
  end

  test "account types are terms" do
    assert_equal "資産", Account.account_type_label(:asset)
    I18n.with_locale(:en) { assert_equal "Liabilities (負債)", Account.account_type_label("liability") }
  end

  # --- on the page

  test "a page in Japanese shows the term alone, with nothing marked up" do
    sign_in
    get accounts_url

    assert_select "h2", text: "資産"
    assert_select "main span[lang]", count: 0
  end

  test "a page in English shows translation and original, the original marked as Japanese" do
    user.update!(locale: "en")
    fiscal_year = book.fiscal_years.create!(year: 2099)
    fiscal_year.revenues.create!(client_name: "クライアントA", amount: 110_000, date: Date.new(2099, 4, 1))
    sign_in

    get accounts_url
    assert_select "h2", text: "Assets (資産)"
    assert_select "h2 span[lang=ja]", text: "資産"

    get fiscal_year_journal_entries_url(fiscal_year)
    assert_select "td", text: "103 Accounts receivable (売掛金)"
    assert_select "td span[lang=ja]", text: "売掛金"
    assert_select "td span[lang=ja]", text: "売上: クライアントA" # a description the app wrote is Japanese as a whole
  end

  test "a page in Chinese shows translation and original too, in full-width brackets" do
    user.update!(locale: "zh-CN")
    sign_in

    get accounts_url
    assert_select "h2", text: "资产（資産）"
    assert_select "h2 span[lang=ja]", text: "資産"
    assert_select "td", text: "普通預金" # the stored name, as data
  end

  # --- the sentences in config/locales

  (I18n.available_locales - [ :ja ]).each do |locale|
    test "#{locale}: Japanese appears only as a term's original, after the glossary's translation of it" do
      stray = translations.fetch(locale.to_s).reject { |key, _text| key.match?(EXAMPLE) }.filter_map do |key, text|
        rest = without_glosses(text, locale)
        left = locale == :en ? rest[/#{CJK}+/o] : (rest[/[\p{Hiragana}\p{Katakana}]+/] || distinct_originals(locale).find { |original| rest.include?(original) })
        "#{key}: #{left} in #{text.inspect}" if left
      end

      assert_empty stray, <<~MESSAGE
        Outside Japanese, an official term is written "translation (original)" in the wording of config/glossary.yml.
        Use that wording, add the term to the glossary, or (for an example of what a user types) end the key in "example".
      MESSAGE
    end

    test "#{locale}: where the Japanese names a term, the translation names it too, with its original" do
      checked = Freemon::Glossary.entries.values.reject(&:everyday).sort_by { |entry| -entry.original.length }
      missing = translations.fetch("ja").flat_map do |key, japanese|
        next [] if UNGLOSSED.key?(key) || key.match?(EXAMPLE)

        text = translations.fetch(locale.to_s)[key].to_s
        named_in(japanese, checked).reject { |entry| glossed?(text, entry, locale) }.map do |entry|
          "#{key}: #{Freemon::Glossary.term(entry.key, locale: locale)} is missing from #{text.inspect}"
        end
      end

      assert_empty missing, <<~MESSAGE
        The Japanese text names an official term, so the reader of another language has to be able to find it
        on a tax form: write it as the glossary does. If the Japanese only happens to contain the word, list
        the key in GlossaryTest::UNGLOSSED with the reason.
      MESSAGE
    end
  end

  test "every listed exception is still needed" do
    assert_empty UNGLOSSED.keys - translations.fetch("ja").keys, "These keys are gone; remove them from GlossaryTest::UNGLOSSED."
  end

  private

  # locale => { key => text }, counted phrases joined into one text.
  def translations
    @translations ||= Rails.root.join("config/locales").children.select(&:directory?).to_h do |dir|
      locale = dir.basename.to_s
      [ locale, dir.glob("*.yml").map { |file| flatten(YAML.load_file(file).fetch(locale)) }.reduce({}, :merge) ]
    end
  end

  def flatten(tree, prefix = nil)
    tree.each_with_object({}) do |(name, value), flat|
      key = [ prefix, name ].compact.join(".")
      if value.is_a?(Hash) && (value.keys - %w[zero one two few many other]).any?
        flat.merge!(flatten(value, key))
      else
        flat[key] = Array(value.is_a?(Hash) ? value.values : value).join("\n")
      end
    end
  end

  # "translation (original)" as a sentence may write it: any case, singular or plural.
  def gloss_pattern(entry, locale)
    translation = entry.translation(locale)
    return Regexp.new(Regexp.escape(entry.original)) if translation == entry.original

    opening, closing = locale.to_s.start_with?("zh") ? %w[（ ）] : [ " (", ")" ]
    stem = Regexp.escape(translation.sub(/s\z/, ""))
    /#{stem}(?:e?s)?#{Regexp.escape(opening)}#{Regexp.escape(entry.original)}#{Regexp.escape(closing)}/i
  end

  def glossed?(text, entry, locale) = text.match?(gloss_pattern(entry, locale))

  def without_glosses(text, locale)
    Freemon::Glossary.entries.values.sort_by { |entry| -entry.original.length }.reduce(text) do |rest, entry|
      rest.gsub(gloss_pattern(entry, locale), " ")
    end
  end

  # Originals that can't be mistaken for the other language's own word.
  def distinct_originals(locale)
    Freemon::Glossary.entries.values.reject { |entry| entry.translation(locale) == entry.original }.map(&:original).sort_by { |original| -original.length }
  end

  # The terms a Japanese text names, the longest first so that 青色申告特別控除 isn't also 青色申告.
  def named_in(japanese, entries)
    rest = japanese.dup
    entries.select { |entry| rest.include?(entry.original) && rest.gsub!(entry.original, "\u0000") }
  end
end
