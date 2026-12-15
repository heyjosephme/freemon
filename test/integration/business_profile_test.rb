# frozen_string_literal: true

require "test_helper"

class BusinessProfileIntegrationTest < ActionDispatch::IntegrationTest
  setup { sign_in }

  test "with nothing saved the page is the form, and saving shows the details" do
    get business_profile_url
    assert_response :success
    assert_select "form[action='#{business_profile_path}'] input[name='business_profile[trade_name]']"
    assert_select "input[name='business_profile[address]'], input[name='business_profile[bank_name]']", count: 0 # lists of their own now
    assert_not BusinessProfile.exists?

    patch business_profile_url, params: { business_profile: { trade_name: "山田デザイン事務所", registration_number: "T1234567890123", registered_on: "2023-10-01" } }
    assert_redirected_to business_profile_url
    follow_redirect!

    assert_select "main form[action='#{business_profile_path}']", count: 0 # the details, not the form (現金を管理する has its own)
    assert_select "dd", text: "山田デザイン事務所"
    assert_select "#invoice-registration dt", text: "登録日"
    assert_select "#invoice-registration dd", text: "2023年10月1日"
    assert_equal Date.new(2023, 10, 1), book.business_profile.registered_on
    assert_select "a[href='#{edit_business_profile_path}']", text: "編集"
    assert_select "a[href='#{new_business_address_path}']", text: "＋ 住所を追加"
    assert_select "a[href='#{new_bank_account_path}']", text: "＋ 振込先を追加"
    assert_select "nav a[href='#{business_profile_path}'][aria-current=page]", text: /事業者情報/
  end

  test "the 登録日 is optional and nothing else reads it" do
    book.create_business_profile!(name: "山田 太郎", registration_number: "T1234567890123")

    get business_profile_url
    assert_select "#invoice-registration dd", text: "—"

    patch business_profile_url, params: { business_profile: { registered_on: "2024-04-01" } }
    assert_equal Date.new(2024, 4, 1), book.reload.business_profile.registered_on
    patch business_profile_url, params: { business_profile: { registered_on: "" } }
    assert_nil book.reload.business_profile.registered_on
  end

  test "the sidebar has 事業者情報, 勘定科目 and 帳簿 under 設定, apart from 請求書・領収書" do
    get business_profile_url

    groups = css_select("nav details").to_h { |group| [ group.at("summary").text.strip, group.css("div a").map { |link| link.text.strip } ] }
    assert_equal %w[事業者情報 勘定科目 帳簿], groups.fetch("設定")
    assert_equal %w[取引先], groups.fetch("請求")
    assert_equal %w[定期経費], groups.fetch("共通")
    assert_select "nav details[open] summary", text: "設定" # open on its own pages

    get new_bank_account_url
    assert_select "nav details[open] summary", text: "設定"
    assert_select "nav a[href='#{business_profile_path}'][aria-current=page]"
  end

  test "addresses are added, edited, made the default and deleted from the page" do
    book.create_business_profile!(name: "山田 太郎")

    get business_profile_url
    assert_select "p", text: "住所が未登録のため、書類に住所は印字しません。"

    post business_addresses_url, params: { business_address: { label: "自宅", postal_code: "150-0001", address: "東京都渋谷区1-2-3" } }
    assert_redirected_to business_profile_url
    assert_equal "住所を追加しました。", flash[:notice]
    post business_addresses_url, params: { business_address: { label: "事務所", address: "東京都港区4-5-6" } }
    home, office = book.business_addresses.order(:id).to_a

    get business_profile_url
    assert_equal [ "自宅既定", "事務所" ], css_select("#addresses li > div:first-child > div:first-child").map { |row| row.text.squish }
    assert_select "#addresses li", text: /〒150-0001 東京都渋谷区1-2-3/
    assert_select "#addresses form[action='#{make_default_business_address_path(office)}'] button", text: "既定にする"
    assert_select "#addresses form[action='#{make_default_business_address_path(home)}']", count: 0

    post make_default_business_address_url(office)
    assert_equal "既定の住所を変更しました。", flash[:notice]
    assert_equal office, book.business_addresses.default

    get edit_business_address_url(home)
    assert_select "input[name='business_address[is_default]'][type=checkbox]"
    get edit_business_address_url(office)
    assert_select "input[name='business_address[is_default]']", count: 0 # already the default
    patch business_address_url(office), params: { business_address: { address: "東京都港区7-8-9" } }
    assert_equal [ "東京都港区7-8-9", true ], office.reload.values_at(:address, :is_default)

    patch business_address_url(home), params: { business_address: { address: "", postal_code: "" } }
    assert_response :unprocessable_entity
    assert_select "p.text-negative", text: "住所を入力してください"

    delete business_address_url(office)
    assert_equal "住所を削除しました。", flash[:notice]
    assert_equal [ home ], book.business_addresses.where(is_default: true).to_a
  end

  test "bank accounts are added, edited, made the default and deleted from the page" do
    book.create_business_profile!(name: "山田 太郎")

    get business_profile_url
    assert_select "p", text: "振込先が未登録のため、請求書に振込先は印字しません。"

    post bank_accounts_url, params: { bank_account: { label: "事業用", bank_name: "みずほ銀行", branch: "渋谷支店", number: "7654321", holder: "ヤマダ タロウ" } }
    assert_redirected_to business_profile_url
    assert_equal "振込先を追加しました。", flash[:notice]
    post bank_accounts_url, params: { bank_account: { bank_name: "ネット銀行", number: "1111111", account_type: "checking", is_default: "1" } }
    main, net = book.bank_accounts.order(:id).to_a
    assert_equal net, book.bank_accounts.default

    get business_profile_url
    assert_select "#bank-accounts li:first-child", text: /既定/
    assert_select "#bank-accounts li:first-child", text: /ネット銀行 当座 1111111/
    assert_select "#bank-accounts li", text: %r{事業用\s*みずほ銀行 渋谷支店 普通 7654321 / ヤマダ タロウ}

    post make_default_bank_account_url(main)
    assert_equal "既定の振込先を変更しました。", flash[:notice]
    assert_equal main, book.bank_accounts.default

    post bank_accounts_url, params: { bank_account: { bank_name: "", number: "" } }
    assert_response :unprocessable_entity
    assert_select "p.text-negative", text: "銀行名を入力してください"

    patch bank_account_url(net), params: { bank_account: { branch: "本店" } }
    assert_equal "本店", net.reload.branch

    delete bank_account_url(main)
    assert_equal "振込先を削除しました。", flash[:notice]
    assert_equal [ net ], book.bank_accounts.where(is_default: true).to_a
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
