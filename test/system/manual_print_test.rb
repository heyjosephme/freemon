# frozen_string_literal: true

require "application_system_test_case"

# The documents on paper, as Chrome prints them: the form to fill in by hand
# fits on a sheet or two and is the form alone, and a document prints without
# the screen's furniture.
class ManualPrintTest < ApplicationSystemTestCase
  setup { sign_in }

  test "the 事務手続の規程 prints on one or two sheets: its title, the lines to write on, the date and the name; nothing else" do
    visit manual_path("procedures-template")
    assert_selector ".manual-guide", text: "このひな形の使い方"
    sheets = printed

    assert_operator sheets.size, :<=, 2
    text = sheets.join("\n")
    assert_includes text.gsub(/\s/, ""), "国税関係帳簿に係る電子計算機処理に関する事務手続を明らかにした書類" # its title, over two lines
    assert_includes text, "帳簿の入力は、"
    assert_includes text, "制定日"
    assert_includes text, "氏名（屋号）"
    [ "このひな形の使い方", "この書類の位置づけ", "ホーム", "← 戻る", "使い方と書類", "#", "**", "＿" ].each { |word| assert_not_includes text, word }
  end

  test "a document prints with its title, the software and version, and what it is and is not; without the menu" do
    visit manual_path("system-overview")
    assert_selector "article h1", text: "システム概要書"
    text = printed.join("\n")

    assert_includes text, "システム概要書"
    assert_includes text, "ソフトウェア: Freemon"
    assert_includes text, "この書類の位置づけ"
    assert_includes text, "「伝票番号」" # a name of the interface, in its brackets
    [ "ホーム", "← 戻る", "ログアウト" ].each { |word| assert_not_includes text, word }
  end

  private

  def printed
    pdf = Base64.decode64(page.driver.browser.print_page)
    PDF::Reader.new(StringIO.new(pdf)).pages.map { |sheet| sheet.text.gsub(/[[:blank:]]+/, " ") }
  end
end
