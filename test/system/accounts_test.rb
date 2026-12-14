# frozen_string_literal: true

require "application_system_test_case"

# Signing up, out and in again through the pages themselves.
class AccountsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  driven_by :rack_test

  test "a new person signs up, lands on this year's dashboard, signs out and back in" do
    travel_to Time.zone.local(2031, 5, 10) do
      visit root_path
      assert_selector "h1", text: "ログイン (Sign in)"

      click_on "アカウントを作成"
      fill_in "メールアドレス (Email)", with: "hanako@example.com"
      fill_in "パスワード (Password)", with: PASSWORD
      fill_in "もう一度入力 (Confirm)", with: PASSWORD
      click_on "アカウントを作成"

      assert_text "ようこそ。2031年の帳簿を用意しました。"
      assert_selector "#year-summary"
      assert_selector "nav", text: "hanako@example.com"

      click_on "ログアウト"
      assert_selector "h1", text: "ログイン (Sign in)"
      visit fiscal_years_path
      assert_selector "h1", text: "ログイン (Sign in)" # signed out for real

      fill_in "メールアドレス (Email)", with: "hanako@example.com"
      fill_in "パスワード (Password)", with: PASSWORD
      click_on "ログイン"
      assert_selector "h1", text: "年度一覧 (Fiscal Years)" # where they were going
    end
  end

  test "a forgotten password is reset from the emailed link" do
    mailbox = ActionMailer::Base.deliveries
    visit new_session_path
    click_on "パスワードをお忘れですか？"
    fill_in "メールアドレス (Email)", with: user.email_address
    perform_enqueued_jobs { click_on "再設定用のリンクを送る" }
    assert_text "パスワード再設定の案内を送信しました"

    link = mailbox.last.text_part.body.decoded[%r{https?://\S+/passwords/\S+/edit}]
    visit URI(link).request_uri
    fill_in "新しいパスワード (New password)", with: "a brand new password"
    fill_in "もう一度入力 (Confirm)", with: "a brand new password"
    click_on "パスワードを変更"
    assert_text "パスワードを変更しました。"

    fill_in "メールアドレス (Email)", with: user.email_address
    fill_in "パスワード (Password)", with: "a brand new password"
    click_on "ログイン"
    assert_no_selector "h1", text: "ログイン (Sign in)"
  end
end
