# frozen_string_literal: true

require "test_helper"

# The documents kept beside the books say only what the app does. A person
# checked each sentence against the code when it was written; these tests
# fail the day a document names a screen, a file, a limit or an address the
# app no longer has, or says more than a description may.
class Freemon::ManualTest < ActiveSupport::TestCase
  DOCUMENTS = Freemon::Manual.all
  SOURCES = DOCUMENTS.to_h { |document| [ document.slug, document.source ] }.merge("_note" => Freemon::Manual.read("_note").last).freeze

  teardown { Rails.configuration.x.product_name = "Freemon" }

  test "there are four, each with a title, a line on what it is and a date" do
    assert_equal %w[システム概要書 操作説明書 事務手続の規程（ひな形） 利用者が自分で行うこと], DOCUMENTS.map(&:title)
    DOCUMENTS.each do |document|
      assert document.summary.present?, document.slug
      assert_kind_of Date, document.updated, document.slug
    end
    assert_equal [ "procedures-template" ], DOCUMENTS.select(&:form?).map(&:slug)
    assert_nil Freemon::Manual.find("../../config/master.key")
    assert_nil Freemon::Manual.find("_note")
  end

  test "every screen, menu and button a document names is what the interface calls it" do
    names = interface_names
    unknown = SOURCES.flat_map do |slug, source|
      source.scan(Freemon::Manual::UI_NAME).flatten.uniq.reject { |name| names.any? { |known| known === name } }.map { |name| "#{slug}: #{name}" }
    end

    assert_empty unknown, "These are written as names of the interface ([[…]]) but no Japanese locale text or glossary term is exactly that."
    assert_operator SOURCES.values.sum { |source| source.scan(Freemon::Manual::UI_NAME).size }, :>, 60, "the names are marked, so that they are checked"
  end

  test "the files of the download are the ones the ZIP holds, all of them" do
    mentioned = SOURCES.values.flat_map { |source| source.scan(/[\p{Han}\p{Katakana}・]+\.csv/) }.uniq

    assert_equal YearExport::CSVS.sort, mentioned.sort
    assert_includes SOURCES.fetch("operations"), "ZIPをダウンロード"
  end

  test "limits are the code's: they are inserted, never typed" do
    assert_equal [ 2, 20 ], [ JournalEntry::LATE_AFTER_MONTHS, ShowsLedgerHistory::SHORT ]
    SOURCES.each do |slug, source|
      assert_no_match(/[0-9０-９]+\s*か月を超え/, source, "#{slug}: write {{late_months}}")
      assert_no_match(/最新の\s*[0-9０-９]+\s*件/, source, "#{slug}: write {{history_short}}")
    end
    operations = Freemon::Manual.find("operations").body(mode: "hosted")
    assert_includes operations, "取引の日付から2か月を超えてから入力された仕訳"
    assert_includes operations, "最新の20件が表示され"
  end

  test "the product's name and the version are written in one place and inserted" do
    SOURCES.each { |slug, source| assert_no_match(/Freemon(?!」)/i, source.gsub(/bin\/freemon[^`]*/, ""), "#{slug}: write {{product}}") }
    Rails.configuration.x.product_name = "NorenBooks & Co"

    DOCUMENTS.each do |document|
      html = document.header(mode: "hosted") + document.body(mode: "hosted") + document.note(mode: "hosted")
      assert_includes html, "NorenBooks &amp; Co", document.slug
      assert_no_match(/\{\{|\}\}|\[\[|\]\]/, html, "#{document.slug}: something was left unfilled")
    end
    assert_includes Freemon::Manual.find("operations").header(mode: "hosted"), "バージョン: #{Freemon::Version.current.first(7)}" if Freemon::Version.current
  end

  test "an instance that doesn't know its version says so, and the documents still come" do
    Freemon::Version.instance_variable_set(:@current, nil)

    assert_includes Freemon::Manual.find("system-overview").header(mode: "hosted"), "バージョン: 記録なし"
  ensure
    Freemon::Version.remove_instance_variable(:@current)
  end

  test "a reader is told about their own kind of instance only: no commands for someone whose books a provider runs" do
    DOCUMENTS.each do |document|
      personal, hosted = %w[personal hosted].map { |mode| document.body(mode: mode) }

      assert_no_match(/bin\/freemon|ターミナル|Application Support/, hosted, "#{document.slug}: a hosted reader is shown a command or a folder of someone else's computer")
      assert_no_match(/<!--/, personal + hosted, document.slug)
      assert_no_match(/運営者|運営している人/, personal, "#{document.slug}: there is no provider on one's own computer")
    end
    assert_includes Freemon::Manual.find("operations").body(mode: "personal"), "bin/freemon backup"
    assert_includes Freemon::Manual.find("operations").body(mode: "hosted"), "運営者に確認してください"
    assert_equal SOURCES.values.sum { |source| source.scan("<!-- personal -->").size }, SOURCES.values.sum { |source| source.scan("<!-- hosted -->").size }, "what differs is said for both"
  end

  test "no document claims that a requirement is met, and each says to confirm with the 税務署 or a 税理士" do
    claims = /要件を満た(し|せ)ます(?!か)|要件に適合|準拠し|対応してい(ます|る)|認証を受けています|保証します|控除を受けられます|適用を受けられます/
    SOURCES.each { |slug, source| assert_no_match(claims, source, slug) }

    note = Freemon::Manual.read("_note").last
    assert_includes note, "保証するものではありません"
    assert_includes note, "税務署または税理士に確認してください"
    assert_includes SOURCES.fetch("system-overview"), "第三者による認証（JIIMA認証など）は受けていません"
    DOCUMENTS.reject(&:form?).each { |document| assert_includes document.note(mode: "hosted"), "税務署または税理士" }
  end

  test "what the app lets a user delete is what the 操作説明書 says, and restoring is told with what it costs" do
    operations = SOURCES.fetch("operations")
    personal = Freemon::Manual.find("operations").body(mode: "personal")

    assert_includes operations, "編集の画面のいちばん下にある[[削除]]を押します"
    assert_no_match(/手動仕訳そのものを削除するボタンはありません/, operations)
    assert Rails.application.routes.recognize_path("/fiscal_years/1/journal_entries/1", method: :delete)
    assert_not Rails.application.routes.routes.any? { |route| route.defaults[:controller] == "accounts" && route.defaults[:action] == "destroy" }, "勘定科目を削除する機能はありません"

    [ "先にFreemonを止めます", "履歴も同じです", "いまのデータの写しが自動で1つ取られます", "iCloud、Dropbox", "バックアップのフォルダは、そうした場所に置いてかまいません" ]
      .each { |sentence| assert_includes personal, sentence }
    assert_no_match(/iCloud|止めます/, Freemon::Manual.find("operations").body(mode: "hosted"))
    assert_includes SOURCES.fetch("your-part"), "消費税のために保存する請求書など（インボイスなど）は7年です。迷うときは、すべて7年間保存してください。"
  end

  test "the limits of the history are said plainly" do
    overview = SOURCES.fetch("system-overview")

    assert_includes overview, "履歴を書き換えたり消したりするものはありません"
    assert_includes overview, "別の方法で開いて書き換えることまでは、ソフトウェアでは防げません"
    assert_includes SOURCES.fetch("procedures-template"), "以外の方法で直接編集しない"
    assert_includes overview, "添付しただけで、電子取引データの保存やスキャナ保存について法令が求める要件を満たすわけではありません"
  end

  test "a rule comes with where it is written" do
    part = SOURCES.fetch("your-part")
    sections = part.split(/^## /).drop(1)

    assert_equal 10, sections.size
    sections.first(9).each { |section| assert_includes section, "もとの資料:", section.lines.first }
    [ "追5", "第9条の6 第3項", "A1-15、H4-9", "問43", "問20、問29", "問3、所得税法施行規則 第63条", "問17", "第2条 第2項 第1号・第2号", "問8、問9", "問14、問51", "取扱通達 4-36" ]
      .each { |source| assert_includes part, source }
  end

  test "the form is a form: lines to write on, a date and a name at its end, and nothing of Markdown left in it" do
    form = Freemon::Manual.find("procedures-template")
    html = form.body(mode: "hosted")
    text = Nokogiri::HTML5.fragment(html).tap { |page| page.css(".manual-guide").remove }.text

    assert_operator html.scan('class="blank').size, :>=, 10
    assert_no_match(/[#*_`|]|\[\[|＿＿/, text)
    assert_match(/制定日.*年.*月.*日.*氏名（屋号）/m, text)
    assert_includes text, "取引は月ごとにまとめ、翌月の末日までに入力する。"
    assert_includes text, "これと異なる場合の時期"
    assert_operator text.strip.lines.reject { |line| line.strip.empty? }.size, :<=, 40, "short enough for a sheet or two"
  end

  private

  # Everything the interface says in Japanese: the locale files' texts (a text with %{…} as a pattern) and the glossary's terms.
  def interface_names
    texts = Dir[Rails.root.join("config/locales/ja/*.yml")].flat_map { |file| leaves(YAML.load_file(file)) }
    terms = YAML.load_file(Rails.root.join("config/glossary.yml")).values.map { |term| term.fetch("ja") }
    (texts + terms).map { |text| text.include?("%{") ? Regexp.new("\\A#{Regexp.escape(text).gsub(/%\\\{\w+\\\}/, ".+")}\\z") : text }
  end

  def leaves(node) = node.is_a?(Hash) ? node.values.flat_map { |value| leaves(value) } : [ node.to_s ]
end
