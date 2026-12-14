# frozen_string_literal: true

require "application_system_test_case"

# In a real browser: the sidebar's switcher, and a form left open in a tab
# while another tab moves to a different book.
class BookSwitchTest < ApplicationSystemTestCase
  setup do
    @company = create_book(user: user, name: "合同会社ヤマダ")
    book.clients.create!(name: "個人の取引先")
    @company.clients.create!(name: "会社の取引先")
    sign_in
  end

  test "the switcher moves between a person's books" do
    visit clients_path
    assert_text "個人の取引先"

    find("#book-switcher summary").click
    click_on "合同会社ヤマダ"
    assert_text "帳簿「合同会社ヤマダ」に切り替えました。"

    visit clients_path
    assert_text "会社の取引先"
    assert_no_text "個人の取引先"
    assert_selector "#book-switcher summary", text: "合同会社ヤマダ"
  end

  test "a form opened before switching books in another tab isn't saved into the wrong book" do
    visit new_client_path
    fill_in "名前 (Name)", with: "個人の新しい取引先"

    other_tab = open_new_window
    within_window(other_tab) do
      visit books_path
      click_on "切り替え"
      assert_text "帳簿「合同会社ヤマダ」に切り替えました。"
    end

    click_on "追加"

    assert_text "別のタブで帳簿を切り替えたため、この操作は行いませんでした。"
    assert_not Client.exists?(name: "個人の新しい取引先")
  end
end
