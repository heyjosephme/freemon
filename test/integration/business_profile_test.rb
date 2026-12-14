# frozen_string_literal: true

require "test_helper"

class BusinessProfileIntegrationTest < ActionDispatch::IntegrationTest
  setup { sign_in }

  test "with nothing saved the page is the form, and saving shows the details" do
    get business_profile_url
    assert_response :success
    assert_select "form[action='#{business_profile_path}'] input[name='business_profile[trade_name]']"
    assert_not BusinessProfile.exists?

    patch business_profile_url, params: { business_profile: { trade_name: "山田デザイン事務所", bank_name: "みずほ銀行", bank_account_number: "1234567" } }
    assert_redirected_to business_profile_url
    follow_redirect!

    assert_select "main form", count: 0 # the details, not the form (the sidebar has ログアウト)
    assert_select "dd", text: "山田デザイン事務所"
    assert_select "dd", text: "みずほ銀行"
    assert_select "a[href='#{edit_business_profile_path}']", text: "編集"
    assert_select "nav a[href='#{business_profile_path}'][aria-current=page]", text: /事業者情報/
  end

  test "the edit form updates the one record and keeps the sidebar link current" do
    book.create_business_profile!(name: "山田 太郎")

    get edit_business_profile_url
    assert_select "input[name='business_profile[name]'][value='山田 太郎']"
    assert_select "nav a[href='#{business_profile_path}'][aria-current=page]"

    patch business_profile_url, params: { business_profile: { name: "山田 花子" } }
    assert_equal [ "山田 花子" ], BusinessProfile.pluck(:name)
  end

  test "the empty document list asks only for what is still missing" do
    get documents_url
    assert_select "a[href='#{business_profile_path}']", text: "事業者情報を登録"

    book.create_business_profile!(name: "山田 太郎")
    get documents_url
    assert_select "a", text: "事業者情報を登録", count: 0
    assert_select "a[href='#{new_client_path}']", text: "取引先を追加"

    book.clients.create!(name: "株式会社テックコープ")
    get documents_url
    assert_select "a", text: "取引先を追加", count: 0
    assert_no_match "先に", response.body
  end
end
