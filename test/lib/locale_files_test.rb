# frozen_string_literal: true

require "test_helper"

# The interface's text lives in config/locales/<locale>/<area>.yml. These
# tests keep the languages in step: a key in one is a key in all, with the
# same variables, and the code asks for nothing that isn't there. A missing
# translation fails here (and raises wherever a test renders it) instead of
# falling back to another language without anyone noticing.
class LocaleFilesTest < ActiveSupport::TestCase
  ROOT = Rails.root.join("config/locales")
  PLURAL_FORMS = %w[zero one two few many other].freeze
  # The forms each language's plural rule asks for.
  FORMS_NEEDED = { "ja" => %w[other], "en" => %w[one other], "zh-CN" => %w[other] }.freeze

  # Keys nothing in the code names, because Rails asks for them itself.
  BY_RAILS = %w[errors. activerecord. activemodel. date. time. datetime. number. helpers. support.].freeze

  SOURCES = Dir[Rails.root.join("{app,lib/freemon}/**/*.{rb,erb}")].freeze

  test "every available language has its folder of files, and nothing else is there" do
    assert_equal I18n.available_locales.map(&:to_s).sort, ROOT.children.select(&:directory?).map { |dir| dir.basename.to_s }.sort
    assert_empty ROOT.children.reject(&:directory?).map(&:basename).map(&:to_s), "locale files go in config/locales/<locale>/"
    assert_equal I18n.available_locales.map(&:to_s).sort, FORMS_NEEDED.keys.select { |locale| I18n.available_locales.include?(locale.to_sym) }.sort
  end

  test "each language has the same files, and each file holds only its own language" do
    names = files.transform_values { |paths| paths.map { |path| path.basename.to_s }.sort }
    names.each { |locale, list| assert_equal names.fetch("ja"), list, "config/locales/#{locale} and config/locales/ja differ" }

    files.each do |locale, paths|
      paths.each { |path| assert_equal [ locale ], YAML.load_file(path).keys, "#{relative(path)} must have the single top-level key #{locale}" }
    end
  end

  test "no key is defined twice in one language" do
    files.each do |locale, paths|
      seen = {}
      paths.each do |path|
        flatten(YAML.load_file(path).fetch(locale)).each_key do |key|
          assert_nil seen[key], "#{locale}: #{key} is in #{relative(path)} and in #{seen[key]}"
          seen[key] = relative(path)
        end
      end
    end
  end

  test "a file doesn't say the same key twice (YAML keeps only the last)" do
    files.values.flatten.each do |path|
      duplicates = duplicate_keys(Psych.parse_file(path.to_s).root)
      assert_empty duplicates, "#{relative(path)} repeats #{duplicates.join(", ")}"
    end
  end

  test "every key of one language is a key of every other" do
    others.each do |locale|
      assert_empty translations.fetch("ja").keys - translations.fetch(locale).keys, "in ja but missing from #{locale}"
      assert_empty translations.fetch(locale).keys - translations.fetch("ja").keys, "in #{locale} but missing from ja"
    end
  end

  test "every translation says something" do
    translations.each do |locale, entries|
      blank = entries.select { |_key, value| Array(value.is_a?(Hash) ? value.values : value).any? { |text| !text.is_a?(String) || text.strip.empty? } }
      assert_empty blank.keys, "#{locale}: empty, or not text"
    end
  end

  test "a counted phrase has the plural forms its language needs" do
    translations.each do |locale, entries|
      wrong = entries.select { |_key, value| value.is_a?(Hash) && value.keys.sort != FORMS_NEEDED.fetch(locale).sort }
      assert_empty wrong.keys, "#{locale} needs exactly #{FORMS_NEEDED.fetch(locale).join(" and ")} for a counted phrase"
    end
  end

  test "a translation takes the same variables in every language" do
    others.each do |locale|
      different = translations.fetch("ja").filter_map do |key, japanese|
        other = translations.fetch(locale)[key] or next
        "#{key}: ja #{variables(japanese).to_a} / #{locale} #{variables(other).to_a}" unless variables(japanese) == variables(other)
      end
      assert_empty different
    end
  end

  test "every key the code asks for exists" do
    missing = references.reject { |reference| reference[:dynamic] ? prefix?(reference[:key]) : translations.fetch("ja").key?(reference[:key]) }

    assert_empty missing.map { |reference| "#{reference[:path]}:#{reference[:line]}: #{reference[:key]}#{"…" if reference[:dynamic]}" }, <<~MESSAGE
      The code asks for these keys, and config/locales/ja doesn't have them.
    MESSAGE
  end

  test "every key is asked for somewhere" do
    exact = references.reject { |reference| reference[:dynamic] }.map { |reference| reference[:key] }.to_set
    prefixes = references.select { |reference| reference[:dynamic] }.map { |reference| reference[:key] }
    unused = translations.fetch("ja").keys.reject do |key|
      exact.include?(key) || key.start_with?(*BY_RAILS) || prefixes.any? { |prefix| key.start_with?(prefix) }
    end

    assert_empty unused, "Nothing asks for these keys. Remove them from every language, or use them."
  end

  private

  def files = @files ||= ROOT.children.select(&:directory?).to_h { |dir| [ dir.basename.to_s, dir.glob("*.yml").sort ] }

  def others = files.keys - [ "ja" ]

  def relative(path) = path.relative_path_from(Rails.root).to_s

  # locale => { "views.expenses.index.title" => "経費", "…count" => { "one" => …, "other" => … } }
  def translations
    @translations ||= files.to_h do |locale, paths|
      [ locale, paths.map { |path| flatten(YAML.load_file(path).fetch(locale)) }.reduce({}, :merge) ]
    end
  end

  # A hash of nothing but plural forms is one translation, not a branch.
  def flatten(tree, prefix = nil)
    tree.each_with_object({}) do |(name, value), flat|
      key = [ prefix, name ].compact.join(".")
      if value.is_a?(Hash) && !(value.keys - PLURAL_FORMS).empty?
        flat.merge!(flatten(value, key))
      else
        flat[key] = value
      end
    end
  end

  def duplicate_keys(node, path = [])
    return [] unless node.respond_to?(:children) && node.children

    if node.is_a?(Psych::Nodes::Mapping)
      names = node.children.each_slice(2).map { |key, _value| key.value }
      repeated = names.tally.select { |_name, count| count > 1 }.keys.map { |name| [ *path, name ].join(".") }
      repeated + node.children.each_slice(2).flat_map { |key, value| duplicate_keys(value, [ *path, key.value ]) }
    else
      node.children.flat_map { |child| duplicate_keys(child, path) }
    end
  end

  # %{count} only chooses the form in languages that write "one" without the number.
  def variables(value)
    Array(value.is_a?(Hash) ? value.values : value).flat_map { |text| text.to_s.scan(/%\{(\w+)\}/).flatten }.to_set - (value.is_a?(Hash) ? [ "count" ] : [])
  end

  # Every t("…") in the code: [{ key:, dynamic:, path:, line: }]. A key that
  # starts with a dot belongs to the class of its file, as in
  # Components::Translating; one built with #{…} is checked as far as it is written.
  def references
    @references ||= SOURCES.flat_map do |file|
      path = relative(Pathname(file))
      # Phlex classes ask as views.expenses.index.…; a template, as Rails does, as expenses.index.…
      scope = (path[%r{\Aapp/((?:views|components)/.+)\.rb\z}, 1] || path[%r{\Aapp/views/(.+?)\.\w+\.erb\z}, 1])&.tr("/", ".")
      File.readlines(file).each_with_index.flat_map do |line, index|
        next [] if line.strip.start_with?("#")

        line.scan(/(?<![\w.])(?:I18n\.)?(?:t|translate)\(\s*["']([^"']+)["']/).flatten.map do |key|
          dynamic = key.include?("\#{")
          key = key.sub(/\#\{.*\z/m, "")
          key = "#{scope}#{key}" if key.start_with?(".") && scope
          { key: key, dynamic: dynamic, path: path, line: index + 1 }
        end
      end
    end
  end

  def prefix?(prefix) = translations.fetch("ja").keys.any? { |key| key.start_with?(prefix) }
end
