# frozen_string_literal: true

require "application_system_test_case"

# In Chrome: the sidebar's groups and its account menu, in the column and in
# the narrow screen's top bar.
class SidebarTest < ApplicationSystemTestCase
  setup do
    @fiscal_year = book.fiscal_years.create!(year: 2099)
    sign_in
  end

  teardown do
    page.current_window.resize_to(1400, 1400)
  end

  test "a group opens when its heading is clicked, and the current page's group is already open" do
    visit fiscal_year_path(@fiscal_year)
    within("nav") do
      assert_link "経費"
      assert_link "請求書・領収書"
      assert_no_link "税額計算"

      find("summary", text: "申告").click
      click_on "税額計算"
    end

    assert_current_path tax_summary_fiscal_year_path(@fiscal_year)
    within("nav") do
      assert_selector "a[aria-current=page]", text: "税額計算"
      assert_no_link "キャッシュフロー" # nothing remembers the other groups
    end
  end

  test "the account menu is at the foot of the column and opens upward" do
    visit fiscal_year_path(@fiscal_year)
    assert_no_link "ソースコード"

    trigger = find("#account-menu > summary", text: "アカウント")
    assert_operator bottom_of(trigger), :>, page.current_window.size.last - 200
    trigger.click
    assert_operator bottom_of(find_link("ソースコード")), :<, bottom_of(trigger)

    click_on "ログアウト"
    assert_selector "h1", text: "ログイン"
  end

  test "the account menu leads to the account page, and takes the display name saved there" do
    visit fiscal_year_path(@fiscal_year)
    find("#account-menu > summary", text: "アカウント").click
    click_on "アカウント設定"

    assert_selector "h1", text: "アカウント設定"
    fill_in "表示名", with: "山田 太郎"
    click_on "保存"

    assert_text "アカウント設定を保存しました。"
    assert_selector "#account-menu > summary", text: "山田 太郎"
    assert_no_selector "nav", text: user.email_address
  end

  test "on a narrow screen the groups open in the row of links and the menu drops from the top bar" do
    page.current_window.resize_to(480, 900)
    visit fiscal_year_path(@fiscal_year)

    within("nav") do
      assert_link "ホーム"
      find("summary", text: "申告").click
      assert_link "税額計算"
    end

    trigger = find("#account-menu > summary")
    trigger.click
    assert_operator bottom_of(find_link("ソースコード")), :>, bottom_of(trigger)
    assert_equal 0, evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
  end

  private

  def bottom_of(element)
    element.evaluate_script("this.getBoundingClientRect().bottom")
  end
end
