# frozen_string_literal: true

require "test_helper"

class Freemon::JapaneseMarkupTest < ActiveSupport::TestCase
  test "an official term's original is marked as Japanese on an English page" do
    assert_equal 'Rent (<span lang="ja" class="ja">地代家賃</span>)', mark("Rent (地代家賃)")
    assert_equal '<th class="x">Blue return (<span lang="ja" class="ja">青色申告</span>)</th>', mark('<th class="x">Blue return (青色申告)</th>')
  end

  test "the longest term wins where one contains another" do
    assert_equal '<span lang="ja" class="ja">青色申告特別控除</span>', mark("青色申告特別控除")
    assert_equal '<span lang="ja" class="ja">源泉徴収税額</span> and <span lang="ja" class="ja">源泉徴収</span>', mark("源泉徴収税額 and 源泉徴収")
  end

  test "anything with kana in it is Japanese, as far as the Japanese goes" do
    assert_equal '<td><span lang="ja" class="ja">サーバー代</span> (March)</td>', mark("<td>サーバー代 (March)</td>")
    assert_equal '<span lang="ja" class="ja">自分の文房具</span>', mark("自分の文房具")
    assert_equal "文房具", mark("文房具") # could be either language: left to the page's
  end

  test "tags, attributes and comments are never touched" do
    html = '<input placeholder="地代家賃" value="サーバー代" data-turbo-confirm="a > b"><!-- 地代家賃 --><a title=\'地代家賃\' href="/x">x</a>'

    assert_equal html, mark(html)
  end

  test "text that can't hold a span stays as it is" do
    [ "<title>地代家賃</title>", "<select><option value=\"1\">Rent (地代家賃)</option></select>", "<textarea>サーバー代</textarea>",
      "<script>var a = \"地代家賃\"</script>", "<svg><text>地代家賃</text></svg>", "<head><meta content=\"x\"><title>地代家賃</title></head>" ].each do |html|
      assert_equal html, mark(html)
    end
    assert_equal '<select><option>地代家賃</option></select><p><span lang="ja" class="ja">地代家賃</span></p>', mark("<select><option>地代家賃</option></select><p>地代家賃</p>")
  end

  test "what is already marked as Japanese isn't marked again, and what follows it still is" do
    assert_equal '<span lang="ja">日本語 <span>地代家賃</span></span> <b lang="en">Rent</b> <span lang="ja" class="ja">地代家賃</span>',
                 mark('<span lang="ja">日本語 <span>地代家賃</span></span> <b lang="en">Rent</b> 地代家賃')
    assert_equal '<input lang="ja" value="x"><p><span lang="ja" class="ja">地代家賃</span></p>', mark('<input lang="ja" value="x"><p>地代家賃</p>')
  end

  test "a Japanese page is left alone" do
    assert_same html = "<p>地代家賃 サーバー代</p>", Freemon::JapaneseMarkup.mark(html, locale: :ja)
  end

  test "a page with no Japanese in it comes back as it went in" do
    assert_same html = "<p>Rent</p>", mark(html)
  end

  private

  def mark(html) = Freemon::JapaneseMarkup.mark(html, locale: :en)
end
