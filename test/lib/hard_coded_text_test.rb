# frozen_string_literal: true

require "test_helper"
require "prism"

# Text a person reads comes from config/locales (or the glossary), never from
# a string in the code. This reads the source and fails on a literal that
# would reach the screen:
#
#   written   any string with Japanese or Chinese in it, anywhere in the app;
#   shown     a string with words in it where text goes: an element's content,
#             `plain`, a label or button, placeholder:, title:, notice: …;
#   sentence  in views and components, any string that starts like a sentence
#             or a label ("Save", "Amount to pay"), wherever it is.
#
# It is a search, not a proof: it knows where text usually goes, and what is
# deliberately Japanese (the PDF, journal descriptions, sample data) is listed
# below with its reason. An exception's message (`raise X, "…"`) is left
# alone: it is for the log, and what a person is told is written where the
# exception is rescued.
class HardCodedTextTest < ActiveSupport::TestCase
  RUBY = Dir[Rails.root.join("{app,lib/freemon}/**/*.rb")].freeze
  ERB = Dir[Rails.root.join("app/**/*.{html,text}.erb")].freeze
  JAVASCRIPT = Dir[Rails.root.join("app/javascript/**/*.js")].freeze

  CJK = /[\p{Han}\p{Hiragana}\p{Katakana}]/
  WORD = /[A-Za-z]{2,}/
  SENTENCE = /\A[A-Z][a-z]{2,}(\s|[.:?!]?\z)/
  # The same in every language.
  NEUTRAL = %w[Freemon PDF CSV].freeze

  # Methods whose plain arguments are text, and options whose values are.
  TEXT_METHODS = %i[plain submit label button_to link_to legend option add].freeze
  TEXT_OPTIONS = %i[placeholder title alt label hint text message prompt include_blank confirm turbo_confirm aria_label
                    notice alert subtitle heading caption empty description summary].freeze

  # Whole files that are Japanese on purpose: path => why.
  JAPANESE_FILES = {
    "app/services/document_pdf.rb" => "a 請求書 or 領収書 is always Japanese, whatever language its author reads",
    "app/services/journal_entry_sync.rb" => "journal descriptions are bookkeeping data, stored in Japanese",
    "app/models/chart_of_accounts.rb" => "account names are bookkeeping data, stored in Japanese",
    "app/models/month_shift.rb" => "reads the months written in Japanese documents",
    "lib/freemon/demo.rb" => "sample data, which is bookkeeping data",
    "app/services/csv_import.rb" => "a CSV's column names are a file format, and its messages a rake task's output",
    "app/services/expense_import.rb" => "a CSV's column names are a file format, and its messages a rake task's output",
    "app/services/revenue_import.rb" => "a CSV's column names are a file format, and its messages a rake task's output",
    "app/services/receipt_extraction.rb" => "its error reaches the log and the eval task only",
    "app/services/receipt_extraction/anthropic_provider.rb" => "provider errors reach the log and the eval task only",
    "app/services/receipt_extraction/replay_provider.rb" => "the eval task's output",
    "app/services/receipt_extraction/evaluation.rb" => "reads Japanese company names and amounts in the eval's ground truth",
    "app/services/receipt_extraction/japanese_date.rb" => "reads the dates printed on Japanese receipts",
    "app/services/receipt_extraction/schema.rb" => "the prompt: it asks for a Japanese description, which becomes bookkeeping data",
    "app/services/receipt_extraction/checker.rb" => "check reasons are stored with the scan; nothing shows them yet (see CLAUDE.md)"
  }.freeze

  # Single strings: "path: the literal" => why.
  ALLOWED = {
    "app/components/base.rb: Before " => "an HTML comment naming the component, in development only",
    "lib/freemon/japanese_markup.rb: <span lang=\"ja\" class=\"ja\">" => "markup, not text",
    "lib/freemon/japanese_markup.rb: </span>" => "markup, not text",
    "app/views/documents/form.rb: document[lines_attributes][" => "a field's name, not text",
    "lib/freemon/locale.rb: 日本語" => "a language's name is written in that language",
    "lib/freemon/locale.rb: 简体中文" => "a language's name is written in that language",
    "app/models/client.rb: 御中" => "敬称 as printed on a document",
    "app/models/client.rb: 様" => "敬称 as printed on a document",
    "app/models/business_profile.rb: 普通" => "口座種別 as printed on a document",
    "app/models/business_profile.rb: 当座" => "口座種別 as printed on a document",
    "app/models/document.rb: 請求書" => "a document's heading, as printed",
    "app/models/document.rb: 領収書" => "a document's heading, as printed",
    "app/models/document.rb: として" => "a 領収書's 但し書き, as printed",
    "app/models/document.rb: 年の年度がありません" => "an exception's message, for the log",
    "app/models/document_line.rb: 時間" => "単位 as printed on a document",
    "app/models/document_line.rb: 日" => "単位 as printed on a document",
    "app/models/document_line.rb: 式" => "単位 as printed on a document",
    "app/models/document_line.rb: 個" => "単位 as printed on a document"
  }.freeze

  # Not yet moved into config/locales. Each area's commit takes its files off
  # this list; a file that no longer has anything to report must come off too.
  PENDING = Rails.root.join("test/lib/hard_coded_text_pending.txt").then { |file| file.exist? ? file.readlines(chomp: true).reject(&:blank?) : [] }.freeze

  test "no text is written into the code" do
    offenses = findings.reject { |finding| PENDING.include?(finding.path) }

    assert_empty offenses.map(&:to_s), <<~MESSAGE
      These strings would be shown as they are, in every language. Move the text to config/locales/<locale>/
      and ask for it with t("…") (or term(:…) for an official term). If it is deliberately Japanese
      (a PDF, bookkeeping data), list it in HardCodedTextTest with the reason.
    MESSAGE
  end

  test "the list of files still to be translated only gets shorter" do
    done = PENDING - findings.map(&:path)

    assert_empty done, "Nothing is left to report in these files: remove them from test/lib/hard_coded_text_pending.txt."
  end

  test "every listed exception still matches something" do
    unused = ALLOWED.keys.reject { |entry| @used.include?(entry) } if findings

    assert_empty unused, "These exceptions no longer match any string; remove them from HardCodedTextTest::ALLOWED."
    assert_empty JAPANESE_FILES.keys.reject { |path| Rails.root.join(path).exist? }, "These files are gone; remove them from JAPANESE_FILES."
  end

  # The scan itself: what it must catch, and what it must leave alone.
  test "the scan finds text where text goes, and nothing in class names, keys and paths" do
    view = Rails.root.join("app/views/samples/show.rb")
    caught = {
      'h1 { "経費" }' => "written", 'x = paid ? "納付" : "還付"' => "written", 'DATE = /(\d+)月分/' => "written",
      'h1 { "Expenses" }' => "shown", 'p { "#{count} items" }' => "shown", 'plain "Saved"' => "shown",
      'f.label :name, "Name"' => "shown", 'f.submit "Save"' => "shown", 'button_to "Delete", path' => "shown",
      'input(placeholder: "e.g. rent")' => "shown", 'a(href: path, title: paid ? "paid" : "open") { icon }' => "shown",
      'redirect_to path, notice: "Saved."' => "shown", 'errors.add(:amount, "must be positive")' => "shown",
      'LABELS = { standard: "Standard method" }.freeze' => "sentence", 'item "Home", "house", root_path' => "sentence"
    }
    caught.each { |code, rule| assert_equal [ rule ], ruby_findings(view, code).map(&:rule).uniq, code }

    [ 'h1(class: "font-display text-3xl") { t(".title") }', 'render Icon.new("house", class: "h-4 w-4")', 'p { "#{yen(amount)} · #{percent}%" }',
      'a(href: "/fiscal_years") { t("common.back") }', 'input(type: "hidden", name: "_method", value: "patch")',
      'p { "Freemon" }', "# 経費 in a comment" ].each do |code|
      assert_empty ruby_findings(view, code).map(&:to_s), code
    end

    assert_equal %w[written], ruby_findings(Rails.root.join("app/models/sample.rb"), 'validates :name, presence: { message: "入力してください" }').map(&:rule)
    assert_empty ruby_findings(Rails.root.join("app/models/sample.rb"), 'raise ArgumentError, "Unknown kind"')
    assert_empty ruby_findings(Rails.root.join("app/models/sample.rb"), 'raise NotIssuable, "下書きではありません" unless draft?')
  end

  test "the scan reads templates and JavaScript too" do
    template = Rails.root.join("app/views/samples/show.html.erb")
    assert_equal %w[shown], erb_findings(template, "<p>Hello there</p>").map(&:rule)
    assert_equal %w[written], erb_findings(template, '<%= link_to "再設定する", path %>').map(&:rule)
    assert_equal %w[shown], erb_findings(template, '<img alt="Logo of the app">').map(&:rule)
    assert_empty erb_findings(template, "<p class=\"mb-6 text-sm\"><%= t(\".intro\") %></p>\n<%# 経費 %>\n<!-- note -->\n<title>Freemon</title>")

    script = Rails.root.join("app/javascript/controllers/sample_controller.js")
    assert_equal %w[written], javascript_findings(script, 'this.show("表示できませんでした。")').map(&:rule)
    assert_equal %w[written], javascript_findings(script, "el.innerHTML = `<span class=\"text-positive\">借方 ${a}</span>`").map(&:rule)
    assert_equal %w[sentence], javascript_findings(script, 'alert("Could not load the preview")').map(&:rule)
    assert_empty javascript_findings(script, "// 支払期限 from the client\nfetch(url, { method: \"POST\", headers: { \"X-CSRF-Token\": token } })\n/* 経費 */")
  end

  Finding = Data.define(:path, :line, :rule, :text) do
    def to_s = "#{path}:#{line}: #{rule}: #{text.strip.truncate(60)}"
  end

  private

  def findings
    @used ||= Set.new
    @findings ||= (RUBY.flat_map { |file| ruby_findings(file) } + ERB.flat_map { |file| erb_findings(file) } +
                   JAVASCRIPT.flat_map { |file| javascript_findings(file) }).reject { |finding| excused?(finding) }.uniq
  end

  def relative(file) = Pathname(file).relative_path_from(Rails.root).to_s

  def excused?(finding)
    return true if JAPANESE_FILES.key?(finding.path)

    entry = "#{finding.path}: #{finding.text}"
    @used << entry if ALLOWED.key?(entry)
    ALLOWED.key?(entry)
  end

  def wordy?(text) = text.match?(CJK) || (text.match?(WORD) && NEUTRAL.exclude?(text.strip))

  # --- Ruby, by its syntax tree

  def ruby_findings(file, source = File.read(file))
    path = relative(file)
    screen = path.start_with?("app/views/", "app/components/")
    found = []
    walk(Prism.parse(source).value, false) do |node, shown|
      literal_parts(node).each do |text, line|
        rule =
          if text.match?(CJK) then "written"
          elsif shown && wordy?(text) then "shown"
          elsif screen && text.match?(SENTENCE) && NEUTRAL.exclude?(text.strip) then "sentence"
          end
        found << Finding.new(path:, line:, rule:, text:) if rule
      end
    end
    found
  end

  # Yields every node with whether it sits where text goes.
  def walk(node, shown, &block)
    return unless node

    yield node, shown
    case node
    when Prism::CallNode
      return if node.name == :raise && node.receiver.nil? # an exception's message is for the log

      walk(node.receiver, false, &block)
      text_method = TEXT_METHODS.include?(node.name)
      node.arguments&.arguments&.each { |argument| walk(argument, text_method && string?(argument), &block) }
      walk(node.block, false, &block)
    when Prism::BlockNode, Prism::LambdaNode
      statements = node.body.is_a?(Prism::StatementsNode) ? node.body.body : []
      statements.each_with_index { |statement, index| walk(statement, index == statements.size - 1 && string?(statement), &block) }
      walk(node.body, false, &block) unless node.body.is_a?(Prism::StatementsNode)
    when Prism::AssocNode
      text_option = node.key.is_a?(Prism::SymbolNode) && TEXT_OPTIONS.include?(node.key.unescaped.to_sym)
      walk(node.key, false, &block)
      walk(node.value, text_option && text_value?(node.value), &block)
    when Prism::IfNode, Prism::UnlessNode
      # A ternary where text goes is text on both sides.
      walk(node.predicate, false, &block)
      [ node.statements, node.respond_to?(:subsequent) ? node.subsequent : node.else_clause ].each { |branch| walk(branch, shown, &block) }
    when Prism::StatementsNode, Prism::ElseNode, Prism::ParenthesesNode
      node.compact_child_nodes.each { |child| walk(child, shown, &block) }
    when Prism::InterpolatedStringNode
      node.parts.each { |part| walk(part, false, &block) unless part.is_a?(Prism::StringNode) }
    else
      node.compact_child_nodes.each { |child| walk(child, false, &block) }
    end
  end

  def string?(node) = node.is_a?(Prism::StringNode) || node.is_a?(Prism::InterpolatedStringNode)

  def text_value?(node)
    string?(node) || node.is_a?(Prism::IfNode) || node.is_a?(Prism::ParenthesesNode)
  end

  # [text, line] for each literal piece of a string, regexp or symbol node.
  def literal_parts(node)
    case node
    when Prism::StringNode, Prism::RegularExpressionNode, Prism::SymbolNode, Prism::XStringNode
      [ [ node.unescaped.to_s, node.location.start_line ] ]
    when Prism::InterpolatedStringNode, Prism::InterpolatedRegularExpressionNode, Prism::InterpolatedSymbolNode
      node.parts.grep(Prism::StringNode).map { |part| [ part.unescaped.to_s, part.location.start_line ] }
    else
      []
    end
  end

  # --- ERB: the text between the tags, and the strings in its Ruby

  def erb_findings(file, source = File.read(file))
    path = relative(file)
    found = []

    source.scan(/<%(?!#)=?(.*?)%>/m) do
      code = Regexp.last_match(1)
      line = source[0...Regexp.last_match.begin(0)].count("\n") + 1
      code.scan(/"((?:[^"\\]|\\.)*)"|'((?:[^'\\]|\\.)*)'/).flatten.compact.each do |text|
        literal = text.gsub(/\#\{.*?\}/, "")
        rule = literal.match?(CJK) ? "written" : (literal.match?(SENTENCE) && NEUTRAL.exclude?(literal.strip) ? "sentence" : nil)
        found << Finding.new(path:, line:, rule:, text: literal) if rule
      end
    end

    markup = [ /<%.*?%>/m, /<!--.*?-->/m, %r{<style.*?</style>}m ].reduce(source) do |text, hidden|
      text.gsub(hidden) { |match| match.gsub(/[^\n]/, "") }
    end
    markup.scan(/\b(?:title|alt|placeholder|aria-label)="([^"]*)"/) do |(text)|
      found << Finding.new(path:, line: markup[0...Regexp.last_match.begin(0)].count("\n") + 1, rule: "shown", text:) if wordy?(text)
    end
    markup.gsub(/<[^>]*>/m) { |tag| tag.gsub(/[^\n]/, "") }.each_line.with_index do |text, index|
      found << Finding.new(path:, line: index + 1, rule: "shown", text: text.strip) if wordy?(text)
    end
    found
  end

  # --- JavaScript: its string literals, comments left out

  def javascript_findings(file, source = File.read(file))
    path = relative(file)
    javascript_strings(source).filter_map do |text, line|
      literal = text.gsub(/\$\{.*?\}/m, " ").gsub(/<[^>]*>/, " ")
      rule =
        if literal.match?(CJK) then "written"
        elsif literal.match?(/\b[A-Z][a-z]+ [a-z]+/) || literal.match?(/\b[a-z]{2,} [a-z]{2,} [a-z]{2,}\b/) then "sentence"
        end
      Finding.new(path:, line:, rule:, text: literal.squish) if rule
    end
  end

  # [contents, line] of every '…', "…" and `…`, skipping // and /* */ comments.
  def javascript_strings(source)
    strings = []
    line = 1
    index = 0
    while index < source.length
      char = source[index]
      pair = source[index, 2]
      if pair == "//"
        index = source.index("\n", index) || source.length
      elsif pair == "/*"
        close = source.index("*/", index + 2) || source.length
        line += source[index...close].count("\n")
        index = close + 2
      elsif [ "'", '"', "`" ].include?(char)
        close = index + 1
        close += (source[close] == "\\" ? 2 : 1) while close < source.length && source[close] != char
        contents = source[(index + 1)...close].to_s
        strings << [ contents, line ]
        line += contents.count("\n")
        index = close + 1
      else
        line += 1 if char == "\n"
        index += 1
      end
    end
    strings
  end
end
