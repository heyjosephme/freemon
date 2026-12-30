# frozen_string_literal: true

require "test_helper"

# 使い方と書類 inside the app: where it is reached from, what each page
# shows, and that nothing on it comes from outside.
class ManualsTest < ActionDispatch::IntegrationTest
  teardown do
    Rails.configuration.x.personal = false
    Rails.configuration.x.demo = false
  end

  test "signed out, the documents lead to the sign-in page" do
    get manuals_url
    assert_redirected_to new_session_url
    get manual_url("operations")
    assert_redirected_to new_session_url
  end

  test "they are reached from the account menu and from the download page" do
    sign_in
    fiscal_year = book.fiscal_years.create!(year: 2028)

    get fiscal_year_url(fiscal_year)
    assert_select "#account-menu a[href=?]", manuals_path, text: "使い方と書類"

    get fiscal_year_export_url(fiscal_year)
    assert_select "#export-manual a[href=?]", manuals_path, text: "ファイルの内容と、帳簿と一緒に保存しておく書類はこちら"
  end

  test "the list names the four, and each opens with its title, the software, the version and its date" do
    sign_in

    get manuals_url
    assert_select "h1", text: "使い方と書類"
    assert_equal Freemon::Manual.all.map(&:title), css_select("main a[href^='/manual/']").map(&:text)
    assert_select "#manual-language", count: 0

    Freemon::Manual.all.reject(&:form?).each do |document|
      get manual_url(document.slug)
      assert_response :success
      assert_select "article#manual[lang=ja] h1", text: document.title
      assert_select ".manual-header p", text: /ソフトウェア: Freemon[[:space:]]+／[[:space:]]+バージョン: \S+[[:space:]]+／[[:space:]]+書類の日付: #{document.updated}/
      assert_select ".manual-note h2", text: "この書類の位置づけ"
      assert_select "button[data-controller=print]", text: "印刷"
      assert_select "main a.print\\:hidden, main div.print\\:hidden a", text: "← 戻る"
    end

    get manual_url("nothing-here")
    assert_response :not_found
  end

  test "a name of the interface is set apart, and a table and a list are what they are" do
    sign_in

    get manual_url("operations")
    assert_select "article .ui-name", text: "＋ 経費を追加"
    assert_select "article table th", text: "ファイル"
    assert_select "article table td", text: "訂正削除履歴.csv"
    assert_select "article ol li", minimum: 6
  end

  test "the form prints as the form alone: its title, the blanks, the signature; how to use it and what it is stay on the screen" do
    sign_in

    get manual_url("procedures-template")
    assert_select "article h1", text: "国税関係帳簿に係る電子計算機処理に関する事務手続を明らかにした書類", count: 1
    assert_select ".manual-header", count: 0
    assert_select ".manual-guide", text: /このひな形の使い方/
    assert_select ".manual-note.print\\:hidden"
    assert_select "article span.blank", minimum: 10
    assert_select ".manual-signature", text: /制定日/
    assert_match(/\.manual-guide\{[^}]*\}/, Rails.root.join("app/assets/builds/tailwind.css").read)
    assert_match(/@media print\{[^@]*\.manual-guide\{display:none\}/, Rails.root.join("app/assets/builds/tailwind.css").read)
  end

  test "on one's own computer the documents speak of this computer; where a provider runs it, of the provider" do
    sign_in
    get manual_url("operations")
    assert_select "article", text: /運営者に確認してください/
    assert_select "article code", count: 0

    Rails.configuration.x.personal = true
    get manual_url("operations")
    assert_select "article code", text: "bin/freemon backup"
    assert_select "article", text: /運営者/, count: 0
    get manual_url("system-overview")
    assert_select "article", text: /このパソコンの中に保存されます/
  end

  test "in English and Chinese one line says the documents are Japanese and why, and the documents stay as they are" do
    sign_in
    japanese = (get manual_url("your-part")) && css_select("article#manual").to_s

    { "en" => "These documents are in Japanese only: they are the papers kept beside the books for a Japanese tax office, which reads them in Japanese.",
      "zh-CN" => "这些文件只有日语版：它们是与账簿一起保存、供日本税务署查阅的文件。" }.each do |locale, line|
      user.update!(locale: locale)
      get manuals_url
      assert_select "#manual-language", text: line
      get manual_url("your-part")
      assert_select "#manual-language", text: line
      assert_equal japanese, css_select("article#manual").to_s, "#{locale}: the document is the same document"
    end
  end

  test "nothing on a document's page is fetched from outside, and no record of the book is on it" do
    sign_in
    book.fiscal_years.create!(year: 2028).expenses.create!(description: "秘密の経費", payee: "秘密の店", amount: 12_345, date: Date.new(2028, 1, 5))

    ([ manuals_url ] + Freemon::Manual::SLUGS.map { |slug| manual_url(slug) }).each do |page|
      get page
      outside = css_select("main [src], main link[href], main img").map { |element| element["src"] || element["href"] }.reject { |address| address.start_with?("/") }
      assert_empty outside, page
      assert_select "main a[href^=http]", count: 0
      assert_no_match(/秘密|12,345/, css_select("main").to_s)
    end
  end

  test "the demo shows them too" do
    Rails.configuration.x.demo = true
    Freemon::Demo.seed

    get manuals_url
    assert_response :success
    get manual_url("system-overview")
    assert_select "article h1", text: "システム概要書"
  end
end
