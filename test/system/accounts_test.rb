# frozen_string_literal: true

require "application_system_test_case"

# Signing up, out and in again through the pages themselves.
class AccountsTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  driven_by :rack_test

  # The tests with mail read the whole mailbox, which outlives a test.
  setup { ActionMailer::Base.deliveries.clear }

  test "a new person signs up, lands on this year's dashboard, signs out and back in" do
    travel_to Time.zone.local(2031, 5, 10) do
      visit root_path
      assert_selector "h1", text: "ログイン"

      click_on "アカウントを作成"
      fill_in "メールアドレス", with: "hanako@example.com"
      fill_in "パスワード", with: PASSWORD
      fill_in "もう一度入力", with: PASSWORD
      click_on "アカウントを作成"

      assert_text "ようこそ。2031年の帳簿を用意しました。"
      assert_selector "#year-summary"
      assert_selector "#account-menu", text: "アカウント" # signed in; the address is only on the account page
      assert_equal "hanako@example.com", Session.order(:id).last.user.email_address

      find("#account-menu > summary").click
      click_on "ログアウト"
      assert_selector "h1", text: "ログイン"
      visit fiscal_years_path
      assert_selector "h1", text: "ログイン" # signed out for real

      fill_in "メールアドレス", with: "hanako@example.com"
      fill_in "パスワード", with: PASSWORD
      click_on "ログイン"
      assert_selector "h1", text: "年度一覧" # where they were going
    end
  end

  test "with mail, a new person signs up, opens the link in their inbox and lands on the dashboard" do
    turn_mail_on
    mailbox = ActionMailer::Base.deliveries

    visit sign_up_path
    fill_in "メールアドレス", with: "hanako@example.com"
    fill_in "パスワード", with: PASSWORD
    fill_in "もう一度入力", with: PASSWORD
    perform_enqueued_jobs { click_on "アカウントを作成" }
    assert_selector "h1", text: "メールを確認してください"
    assert_text "hanako@example.com 宛にメールを送りました。"

    # Not in yet: the password alone gets the same page, and another mail.
    visit new_session_path
    fill_in "メールアドレス", with: "hanako@example.com"
    fill_in "パスワード", with: PASSWORD
    perform_enqueued_jobs { click_on "ログイン" }
    assert_selector "h1", text: "メールを確認してください"
    perform_enqueued_jobs { click_on "メールをもう一度送る" }
    assert_text "メールをもう一度送りました。"
    assert_equal [ [ "hanako@example.com" ] ] * 3, mailbox.map(&:to)

    link = mailbox.last.text_part.body.decoded[%r{https?://\S+/email_verification/\S+}]
    visit URI(link).request_uri
    assert_text "hanako@example.com を、あなたのメールアドレスとして確認します。"
    click_on "このメールアドレスを確認する"
    assert_text "メールアドレスを確認しました。"
    assert_selector "#year-summary"
    assert_selector "#account-menu", text: "アカウント" # signed in; the address is only on the account page
    assert_equal "hanako@example.com", Session.order(:id).last.user.email_address
  end

  test "without mail, the forgotten-password page says who to ask and offers nothing to send" do
    visit new_session_path
    click_on "パスワードをお忘れですか？"

    assert_text "このサーバーの管理者に再設定を依頼してください。"
    assert_no_field "メールアドレス"
    click_on "ログインに戻る"
    assert_selector "h1", text: "ログイン"
  end

  test "a forgotten password is reset from the emailed link" do
    turn_mail_on
    mailbox = ActionMailer::Base.deliveries
    visit new_session_path
    click_on "パスワードをお忘れですか？"
    fill_in "メールアドレス", with: user.email_address
    perform_enqueued_jobs { click_on "再設定用のリンクを送る" }
    assert_text "パスワード再設定の案内を送信しました"

    link = mailbox.last.text_part.body.decoded[%r{https?://\S+/passwords/\S+/edit}]
    visit URI(link).request_uri
    fill_in "新しいパスワード", with: "a brand new password"
    fill_in "もう一度入力", with: "a brand new password"
    click_on "パスワードを変更"
    assert_text "パスワードを変更しました。"

    fill_in "メールアドレス", with: user.email_address
    fill_in "パスワード", with: "a brand new password"
    click_on "ログイン"
    assert_no_selector "h1", text: "ログイン"
  end
end
